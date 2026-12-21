class_name EconomyState
extends RefCounted

## Single source of truth for the Robust 5-Currency Layered Incremental Economy:
## Composes CurrencyLedger (scrap, shards, essence, permits, relics) while exposing
## zero-drift properties, O(1) cached combat/yield multipliers, 3x First-Clear Shard
## bounties, Stage 2 Essence unlock, Post-Ascension Stage 4+ Obsidian Relics,
## 4 escalating Refinery transmuters, Golden Frenzies, Rally Fever & Team Hype.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const CurrencyLedgerScript := preload("res://scripts/incremental/currency_ledger.gd")
const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const PrestigeTreeScript := preload("res://scripts/incremental/prestige_tree.gd")
const AutoForemanScript := preload("res://scripts/incremental/auto_foreman.gd")
const EquipmentSystemScript := preload("res://scripts/incremental/equipment_system.gd")
const CollectionTrackerScript := preload("res://scripts/incremental/collection_tracker.gd")

const BUY_MODE_ONE: int = 1
const BUY_MODE_TEN: int = 10
const BUY_MODE_HUNDRED: int = 100
const BUY_MODE_MAX: int = -1
const BUY_MODE_NEXT_MILESTONE: int = -2

const PERMIT_DIVISOR: float = 100000000.0 # 100M lifetime Scrap for 1st Demolition Permit
const MAX_SAFE_PERMITS: float = 9.0e15 # Prevent signed int64 overflow at extreme late-game Scrap
const PERMIT_SOFTCAP: int = 100
const MILESTONE_STEPS: PackedInt32Array = [10, 25, 50, 100, 150, 200, 300, 500]
const VALID_BOSS_IDS: PackedStringArray = [
	"iron_cathedral",
	"walking_foundry",
	"frozen_leviathan",
	"clockwork_colossus",
	"worldbreaker",
]

var ledger: CurrencyLedgerScript

# Zero-drift properties backed directly by CurrencyLedger
var scrap: float:
	get:
		return ledger.get_account("scrap").current if ledger != null else 0.0
	set(v):
		if ledger != null:
			var a := ledger.get_account("scrap")
			a.current = maxf(0.0, v)
			if a.current > a.peak_balance:
				a.peak_balance = a.current

var lifetime_scrap: float:
	get:
		return ledger.get_account("scrap").lifetime_earned if ledger != null else 0.0
	set(v):
		if ledger != null:
			ledger.get_account("scrap").lifetime_earned = maxf(0.0, v)

var run_scrap: float:
	get:
		return ledger.get_account("scrap").run_earned if ledger != null else 0.0
	set(v):
		if ledger != null:
			ledger.get_account("scrap").run_earned = maxf(0.0, v)

var core_shards: int:
	get:
		return int(round(ledger.get_account("shards").current)) if ledger != null else 0
	set(v):
		if ledger != null:
			var a := ledger.get_account("shards")
			a.current = maxf(0.0, float(v))
			if a.current > 0.0:
				a.unlocked = true
				a.discovered = true

var essence: float:
	get:
		return ledger.get_account("essence").current if ledger != null else 0.0
	set(v):
		if ledger != null:
			var a := ledger.get_account("essence")
			a.current = maxf(0.0, v)

var demolition_permits: int:
	get:
		return int(round(ledger.get_account("permits").current)) if ledger != null else 0
	set(v):
		if ledger != null:
			var a := ledger.get_account("permits")
			a.current = maxf(0.0, float(v))
			if a.current > 0.0:
				a.unlocked = true
				a.discovered = true

var relics: int:
	get:
		return int(round(ledger.get_account("relics").current)) if ledger != null else 0
	set(v):
		if ledger != null:
			var a := ledger.get_account("relics")
			a.current = maxf(0.0, float(v))
			if a.current > 0.0:
				a.unlocked = true
				a.discovered = true

var ema_scrap_per_sec: float:
	get:
		return ledger.get_account("scrap").ema_rate if ledger != null else 0.0
	set(v):
		if ledger != null:
			ledger.get_account("scrap").ema_rate = maxf(0.0, v)

var total_permits_earned: int = 0
var total_ascensions: int = 0
var highest_stage_cleared: int = 0
var highest_post_asc_stage: int = 0
var first_clear_stages: Dictionary = {}
var first_post_asc_stages: Dictionary = {}
var refinery_counts: Dictionary = {}
var total_refinery_transmutes: int = 0

var plot_tier_unlocked: int = 0
var farm_current_tier: bool = false
var auto_advance_enabled: bool = true
var contracts_enabled: bool = true
var hide_contract_offers: bool = false

# Milestone 4: Stage Personal Records, Cosmetic Trails & M4 Quality-of-Life Settings
var stage_records: Dictionary = {} # str(stage_idx) -> {"best_sec": float, "last_sec": float, "clears": int}
var avg_clear_sec: float = 0.0
var total_clears_timed: int = 0
var cosmetic_trail_id: String = "default"
var unlocked_trails: Array[String] = ["default"]
# Milestone 5: Projectile Evolution Trees (permanent across Ascensions)
var evolutions_unlocked: Array[String] = []
var active_evolutions: Dictionary = {} # str(elem_id) -> evo_id
# Milestone 6: Boss Megastructures (permanent across Ascensions)
var bosses_defeated: Array[String] = []
var boss_records: Dictionary = {} # boss_id -> {"best_sec": float, "defeats": int}
# Milestone 7: 3-Branch Prestige Skill Tree & Programmable Foreman (permanent across Ascensions)
var prestige_ranks: Dictionary = {} # node_id -> rank (int)
var foreman_config: Dictionary = AutoForemanScript.default_config()
# Milestone 8: 5-Slot Equipment & Lifetime Collection Museum (permanent across Ascensions)
var equipment_owned: Array[String] = []
var equipped_gear: Dictionary = {} # slot -> item_id
var collection: CollectionTrackerScript
var damage_number_density: int = 2 # 0=Off, 1=Compact, 2=Full
var camera_shake_scale: float = 1.0 # 0.0..1.0
var colorblind_mode: bool = false
var cinematics_enabled: bool = true

var levels: Dictionary = {}
var unit_counts: PackedInt32Array = PackedInt32Array()

# Active Golden Frenzies (max 4 concurrent entries)
var active_frenzies: Array[Dictionary] = []

# Player-driven active multipliers
var team_hype_timer: float = 0.0
var team_hype_tier: int = 0
var rally_fever: float = 1.0
var _rally_idle_timer: float = 0.0

# O(1) Cached Combat & Economy Stats
var cached_max_balls: int = 1
var cached_ball_dmg: float = 1.0
var cached_player_swing_mult: float = 1.0
var cached_crater_mult: float = 1.0
var cached_scrap_mult: float = 1.0
var cached_recycle_cd: float = 1.5
var cached_worker_speed_mult: float = 1.0
var cached_offline_hours: float = 4.0
var cached_offline_eff: float = 0.60
var cached_collapse_scrap_mult: float = 2.0
var cached_reaction_scrap_mult: float = 2.5
var cached_frenzy_duration_mult: float = 1.0
var cached_crew_dps_share: float = 0.15
var cached_orbital_cd_mult: float = 1.0
var cached_split_max_mult: int = 2
var cached_pinata_interval_mult: float = 1.0
var cached_shard_bonus: int = 0
var cached_expand_discount: float = 1.0
var cached_ball_storm_bonus: int = 0
var cached_frenzy_scrap_mult: float = 1.0
var cached_frenzy_swing_mult: float = 1.0
var cached_frenzy_crater_mult: float = 1.0

# O(1) Cached Elemental Mastery & Obsidian Relic Stats
var cached_elem_burn_gen_bonus: int = 0
var cached_elem_frost_mult: float = 2.0
var cached_elem_arc_bonus: int = 0
var cached_elem_essence_mult: float = 1.0
var cached_elem_specialist_mult: float = 1.0
var cached_elem_bat_charge_bonus: int = 0
var cached_elem_magma_mult: float = 1.0
var cached_elem_trinity_lv: int = 0
var cached_poison_unlocked: bool = false
var cached_poison_dps_mult: float = 1.0
var cached_void_unlocked: bool = false
var cached_void_gravity_rank: int = 0
var cached_echo_clone_rank: int = 0
var cached_relic_twin_pinata: int = 0
var cached_relic_overcharge_lv: int = 0
var cached_relic_essence_retain: float = 0.0
var cached_relic_auto_refine_lv: int = 0
var cached_relic_split_bonus: int = 0
var cached_relic_all_yield_mult: float = 1.0
var cached_prestige_crit_chance: float = 0.0
var cached_prestige_crit_mult: float = 2.5
var cached_prestige_elem_dmg_mult: float = 1.0
var cached_prestige_starting_charge: int = 0
var cached_prestige_refinery_mult: float = 1.0
var cached_prestige_evo_discount: float = 1.0
var cached_move_speed_mult: float = 1.0

# O(1) affordability thresholds updated in recompute_stats()
var _min_scrap_upgrade_cost: float = INF
var _min_shard_upgrade_cost: int = 2147483647
var _min_essence_upgrade_cost: float = INF
var _min_permit_upgrade_cost: int = 2147483647
var _min_relic_upgrade_cost: int = 2147483647
var _frenzy_dirty: bool = false


func _init() -> void:
	ledger = CurrencyLedgerScript.new()
	collection = CollectionTrackerScript.new()
	unit_counts.resize(VoxelTypes.CREW_UNIT_COUNT)
	unit_counts.fill(0)
	recompute_stats()


static func base_scrap_for_kind(kind: int, audio_mat: int = VoxelTypes.AudioMaterial.STONE) -> float:
	match kind:
		VoxelTypes.BrickKind.STANDARD:
			if audio_mat == VoxelTypes.AudioMaterial.WOOD or audio_mat == VoxelTypes.AudioMaterial.DIRT:
				return 0.25
			return 0.5
		VoxelTypes.BrickKind.ARMORED:
			return 1.5
		VoxelTypes.BrickKind.REINFORCED, VoxelTypes.BrickKind.REGEN, VoxelTypes.BrickKind.VAULT_GATE:
			return 4.0
		VoxelTypes.BrickKind.EXPLOSIVE, VoxelTypes.BrickKind.TURRET, VoxelTypes.BrickKind.MAGMA_SLAG, \
		VoxelTypes.BrickKind.SHIELD_GEN, VoxelTypes.BrickKind.LOCK_NODE:
			return 8.0
		VoxelTypes.BrickKind.CORE:
			return 25.0
		VoxelTypes.BrickKind.INFUSER, VoxelTypes.BrickKind.PRISM:
			return 5.0
		_:
			return 0.25


static func milestone_info(owned: int) -> Dictionary:
	var prev_target: int = 0
	var next_target: int = MILESTONE_STEPS[MILESTONE_STEPS.size() - 1]
	var mult: float = 1.0
	for step_val: int in MILESTONE_STEPS:
		if owned >= step_val:
			prev_target = step_val
			mult *= 2.0
		else:
			next_target = step_val
			break
	if owned >= MILESTONE_STEPS[MILESTONE_STEPS.size() - 1]:
		var extra: int = (owned - MILESTONE_STEPS[MILESTONE_STEPS.size() - 1]) / 100
		prev_target = MILESTONE_STEPS[MILESTONE_STEPS.size() - 1] + extra * 100
		next_target = prev_target + 100
		mult *= pow(2.0, float(extra))
	var span: int = maxi(1, next_target - prev_target)
	var ratio: float = clampf(float(owned - prev_target) / float(span), 0.0, 1.0)
	return {
		"prev": prev_target,
		"next": next_target,
		"ratio": ratio,
		"mult": mult,
	}


func reset_all() -> void:
	ledger.reset_all()
	total_permits_earned = 0
	total_ascensions = 0
	highest_stage_cleared = 0
	highest_post_asc_stage = 0
	first_clear_stages.clear()
	first_post_asc_stages.clear()
	refinery_counts.clear()
	total_refinery_transmutes = 0
	plot_tier_unlocked = 0
	farm_current_tier = false
	auto_advance_enabled = true
	contracts_enabled = true
	hide_contract_offers = false
	stage_records.clear()
	avg_clear_sec = 0.0
	total_clears_timed = 0
	cosmetic_trail_id = "default"
	unlocked_trails = ["default"]
	evolutions_unlocked.clear()
	active_evolutions.clear()
	bosses_defeated.clear()
	boss_records.clear()
	prestige_ranks.clear()
	foreman_config = AutoForemanScript.default_config()
	equipment_owned.clear()
	equipped_gear.clear()
	if collection != null:
		collection.reset()
	damage_number_density = 2
	camera_shake_scale = 1.0
	colorblind_mode = false
	cinematics_enabled = true
	levels.clear()
	unit_counts.fill(0)
	active_frenzies.clear()
	team_hype_timer = 0.0
	team_hype_tier = 0
	rally_fever = 1.0
	_rally_idle_timer = 0.0
	recompute_stats()


static func permit_scrap_bonus_mult(permits: int) -> float:
	var p: int = maxi(0, permits)
	if p <= PERMIT_SOFTCAP:
		return 1.0 + 0.10 * float(p)
	return 1.0 + 10.0 + 0.50 * log(1.0 + float(p - PERMIT_SOFTCAP))


func has_turbo_advance() -> bool:
	return get_level("exp_auto_advance") > 0


func get_superconduct_grid_mult() -> float:
	return 1.0 + 0.20 * float(get_level("syn_superconduct_grid"))


func get_recycle_speed_mult() -> float:
	return BalanceConfigScript.RECYCLE_COOLDOWN_BASE_SEC / maxf(BalanceConfigScript.RECYCLE_COOLDOWN_MIN_SEC, cached_recycle_cd)


func get_twin_cannons_mult() -> float:
	var lv: int = get_level("syn_twin_cannons")
	if lv <= 0:
		return 1.0
	var rookies: int = mini(50, unit_counts[VoxelTypes.CrewUnitId.ROOKIE_BATTER])
	return 1.0 + float(lv) * (0.35 + 0.08 * float(rookies))


func get_avalanche_bonus_mult() -> float:
	return cached_collapse_scrap_mult


## Pre-multiplier base Scrap/s generated by hired crew (for live add_scrap() which applies cached_scrap_mult).
func get_idle_crew_base_scrap_per_sec(material_tier: int = 1) -> float:
	var n_units: int = mini(unit_counts.size(), BalanceConfigScript.CREW_BASE_SPS.size())
	var raw_sum: float = 0.0
	var twin_mult: float = get_twin_cannons_mult()
	for uid: int in range(n_units):
		var cnt: int = unit_counts[uid]
		if cnt <= 0:
			continue
		var unit_sps: float = float(cnt) * BalanceConfigScript.CREW_BASE_SPS[uid] * float(milestone_info(cnt)["mult"])
		if uid == VoxelTypes.CrewUnitId.PITCHING_CANNON:
			unit_sps *= twin_mult
		raw_sum += unit_sps
	if raw_sum <= 0.0:
		return 0.0
	var tier_scale: float = pow(1.38, float(maxi(0, material_tier - 1)))
	var recycle_boost: float = pow(get_recycle_speed_mult(), 0.35)
	var foreman_boost: float = 1.0 + 0.15 * float(get_level("exp_offline_foreman"))
	return raw_sum * cached_worker_speed_mult * tier_scale * recycle_boost * foreman_boost


## Total effective idle crew Scrap/s (synced 100% with BalanceConfig.CREW_BASE_SPS,
## UpgradePreview, WorkerSim live idle ticks, and Offline Progress).
func get_idle_crew_scrap_per_sec(material_tier: int = 1) -> float:
	var base_sps: float = get_idle_crew_base_scrap_per_sec(material_tier)
	if base_sps <= 0.0:
		return 0.0
	return base_sps * cached_scrap_mult


func get_echo_clone_params() -> Dictionary:
	return BalanceConfigScript.get_echo_clone_rank(get_level("upg_echo_clone"))


func is_poison_unlocked() -> bool:
	return get_level("elem_poison_unlock") > 0


func get_poison_dps_mult() -> float:
	return BalanceConfigScript.poison_dps_multiplier(get_level("elem_poison_corrosion"))


func is_void_unlocked() -> bool:
	return get_level("elem_void_unlock") > 0


func get_void_gravity_rank() -> int:
	return clampi(get_level("elem_void_gravity"), 0, BalanceConfigScript.VOID_GRAVITY_MAX_RANK)


func add_contract_bonus_scrap(amount: float) -> float:
	# Strictly raw grant under ledger source "contracts" — NEVER double-applies global Scrap multipliers
	if amount <= 0.0 or is_nan(amount) or is_inf(amount):
		return 0.0
	var floored: float = floor(amount)
	if floored <= 0.0:
		return 0.0
	return ledger.grant_raw("scrap", floored, "contracts")


# --- Milestone 4: Stage Personal Records, Cosmetic Trails & Visual Evolution Tiers ---

func record_stage_personal_best(stage_idx: int, clear_sec: float) -> Dictionary:
	var sec: float = clampf(clear_sec, 0.01, 86400.0) if (not is_nan(clear_sec) and not is_inf(clear_sec)) else 0.01
	var key: String = str(maxi(0, stage_idx))
	var prev_entry: Dictionary = stage_records.get(key, {}) as Dictionary
	var prev_best: float = float(prev_entry.get("best_sec", 0.0))
	var prev_clears: int = int(prev_entry.get("clears", 0))
	var is_new_record: bool = (prev_best <= 0.0 or sec < prev_best)
	var new_best: float = sec if is_new_record else prev_best
	var new_clears: int = prev_clears + 1
	stage_records[key] = {
		"best_sec": new_best,
		"last_sec": sec,
		"clears": new_clears,
	}
	var prev_total_sec: float = avg_clear_sec * float(total_clears_timed)
	total_clears_timed += 1
	avg_clear_sec = (prev_total_sec + sec) / float(total_clears_timed)
	return {
		"is_new_record": is_new_record,
		"best_sec": new_best,
		"prev_best_sec": prev_best,
		"clears": new_clears,
	}


func is_trail_unlocked(trail_id: String) -> bool:
	if trail_id == "default":
		return true
	return unlocked_trails.has(trail_id)


static func _is_valid_trail_id(trail_id: String) -> bool:
	var clean_id: String = trail_id.strip_edges()
	if clean_id.is_empty():
		return false
	return str(BalanceConfigScript.get_cosmetic_trail(clean_id).get("id", "")) == clean_id


func unlock_cosmetic_trail(trail_id: String) -> bool:
	var clean_id: String = trail_id.strip_edges()
	if not _is_valid_trail_id(clean_id):
		return false
	if unlocked_trails.has(clean_id):
		return false
	unlocked_trails.append(clean_id)
	return true


func set_cosmetic_trail(trail_id: String) -> bool:
	var clean_id: String = trail_id.strip_edges()
	if not _is_valid_trail_id(clean_id):
		return false
	if not is_trail_unlocked(clean_id):
		return false
	cosmetic_trail_id = clean_id
	return true


func get_cannon_visual_tier() -> int:
	return BalanceConfigScript.get_visual_tier(get_level("crew_pitching_cannon"))


func get_bat_visual_tier() -> int:
	return BalanceConfigScript.get_visual_tier(maxi(get_level("upg_ball_dmg"), get_level("upg_charge_swing")))


func get_armor_visual_tier() -> int:
	return BalanceConfigScript.get_visual_tier(get_level("upg_charge_swing") + get_level("upg_crater_radius"))


func get_crew_visual_tier() -> int:
	return BalanceConfigScript.get_visual_tier(maxi(get_level("crew_rookie_batter"), get_level("crew_pro_slugger")))


func get_drone_visual_tier() -> int:
	return BalanceConfigScript.get_visual_tier(get_level("crew_magnet_drone"))


func get_orbital_visual_tier() -> int:
	return BalanceConfigScript.get_visual_tier(get_level("crew_orbital_beam"))


func try_buy_next_milestone(upgrade_id: String) -> Dictionary:
	return try_buy(upgrade_id, BUY_MODE_NEXT_MILESTONE)


func get_level(id: String) -> int:
	return int(levels.get(id, 0))


func get_unit_count(unit_id: int) -> int:
	if unit_id < 0 or unit_id >= unit_counts.size():
		return 0
	return unit_counts[unit_id]


func get_total_crew_count() -> int:
	var total: int = 0
	for i: int in range(unit_counts.size()):
		total += unit_counts[i]
	return total


func get_effective_max_balls() -> int:
	return clampi(cached_max_balls + cached_ball_storm_bonus, 1, VoxelTypes.MAX_SIM_BALLS)


func get_plot_tier_scrap_mult(tier: int = -1) -> float:
	var t: int = plot_tier_unlocked if tier < 0 else tier
	match clampi(t, 0, 3):
		0:
			return 1.0
		1:
			return 2.5
		2:
			return 6.0
		_:
			return 18.0


func add_scrap(base_amount: float, source_mult: float = 1.0, source_tag: String = "voxels") -> float:
	if base_amount <= 0.0:
		return 0.0
	var hype_scrap: float = 1.0 + (0.20 * float(team_hype_tier) * (1.0 + 0.25 * float(get_level("upg_hype_buff")))) if team_hype_timer > 0.0 else 1.0
	var active_bonus: float = 1.0 + (cached_frenzy_scrap_mult - 1.0) + (rally_fever - 1.0) + (hype_scrap - 1.0)
	var extra: float = source_mult * active_bonus
	return ledger.earn("scrap", base_amount, source_tag, extra)


func add_pinata_jackpot_scrap(raw_amount: float) -> float:
	# Grants post-multiplier jackpot Scrap via grant_raw (never double-applies cached_scrap_mult/frenzy/fever).
	if raw_amount <= 0.0 or is_nan(raw_amount) or is_inf(raw_amount):
		return 0.0
	var golden_mult: float = 1.0 + 0.35 * float(get_level("asc_golden_age"))
	var floored: float = floor(raw_amount * golden_mult)
	if floored <= 0.0:
		return 0.0
	return ledger.grant_raw("scrap", floored, "pinata")


func add_offline_scrap(amount: float) -> void:
	if amount <= 0.0 or is_nan(amount) or is_inf(amount):
		return
	ledger.grant_raw("scrap", amount, "offline")


func add_core_shards(n: int, source_tag: String = "cores") -> void:
	var total: int = maxi(0, n)
	if total <= 0:
		return
	ledger.grant_raw("shards", float(total), source_tag)


func add_essence(base_amount: float, source_tag: String = "reactions", extra_mult: float = 1.0) -> float:
	if base_amount <= 0.0 or not ledger.is_unlocked("essence"):
		return 0.0
	return ledger.earn("essence", base_amount, source_tag, extra_mult)


func add_relics(n: int, source_tag: String = "stage_clear") -> void:
	var total: int = maxi(0, n)
	if total <= 0:
		return
	ledger.grant_raw("relics", float(total), source_tag)


func evaluate_currency_unlocks() -> Array[Dictionary]:
	return ledger.evaluate_unlocks(
		highest_stage_cleared,
		total_ascensions,
		highest_post_asc_stage,
		lifetime_scrap
	)


func record_stage_clear(stage_num: int, p_tier: int) -> Dictionary:
	var sn: int = maxi(1, stage_num)
	var is_first_clear: bool = not first_clear_stages.has(sn)
	first_clear_stages[sn] = true
	if sn > highest_stage_cleared:
		highest_stage_cleared = sn

	if total_ascensions >= 1 and sn > highest_post_asc_stage:
		highest_post_asc_stage = sn

	# Evaluate unlocks BEFORE grant_raw so shards/essence/relics unlock events are never swallowed
	var unlocked_events: Array[Dictionary] = evaluate_currency_unlocks()

	var base_shards: int = 3 + 2 * (sn - 1) + 3 * clampi(p_tier, 0, 3) + cached_shard_bonus
	var mult_shards: int = 3 if is_first_clear else 1
	var shards_gained: int = int(round(float(base_shards * mult_shards) * cached_relic_all_yield_mult))
	ledger.grant_raw("shards", float(shards_gained), "first_clear" if is_first_clear else "stage_clear")

	var relics_gained: int = 0
	var is_first_post_asc_clear: bool = false
	if total_ascensions >= 1 and sn >= 4:
		is_first_post_asc_clear = not first_post_asc_stages.has(sn)
		first_post_asc_stages[sn] = true
		var base_rel: int = int(floor(1.0 + float(sn - 3) * 1.5))
		relics_gained = base_rel * (2 if is_first_post_asc_clear else 1)
		ledger.grant_raw("relics", float(relics_gained), "first_clear" if is_first_post_asc_clear else "stage_clear")

	var post_unlocks: Array[Dictionary] = evaluate_currency_unlocks()
	if not post_unlocks.is_empty():
		unlocked_events.append_array(post_unlocks)
	recompute_stats()
	return {
		"stage_number": sn,
		"shards_gained": shards_gained,
		"is_first_clear": is_first_clear,
		"relics_gained": relics_gained,
		"is_first_post_asc_clear": is_first_post_asc_clear,
		"unlocked_events": unlocked_events,
	}


func bump_rally_fever(delta_fever: float) -> void:
	rally_fever = clampf(rally_fever + delta_fever, 1.0, 10.0)
	_rally_idle_timer = 0.0


func bump_crew_rally_fever(delta_fever: float, cap: float = 4.0) -> void:
	if delta_fever <= 0.0:
		return
	var eff_cap: float = clampf(cap, 1.0, 10.0)
	if rally_fever < eff_cap:
		rally_fever = minf(eff_cap, rally_fever + delta_fever)
	if rally_fever <= eff_cap + 0.05:
		_rally_idle_timer = 0.0


func trigger_team_hype(streak: int) -> void:
	var hype_lv: int = get_level("upg_hype_buff")
	team_hype_tier = clampi(1 + streak / 2, 1, 5)
	team_hype_timer = 6.0 + 0.6 * float(hype_lv)
	_frenzy_dirty = true


func activate_frenzy(frenzy_type: int, duration: float = 30.0) -> void:
	if frenzy_type == VoxelTypes.FrenzyType.NONE:
		return
	var scaled_dur: float = maxf(4.0, duration * cached_frenzy_duration_mult)
	for f: Dictionary in active_frenzies:
		if int(f.get("type", 0)) == frenzy_type:
			f["remaining"] = maxf(float(f.get("remaining", 0.0)), scaled_dur)
			f["duration"] = maxf(float(f.get("duration", scaled_dur)), scaled_dur)
			_recompute_frenzy_bonuses()
			return
	if active_frenzies.size() >= 4:
		active_frenzies.pop_front()
	active_frenzies.append({
		"type": frenzy_type,
		"remaining": scaled_dur,
		"duration": scaled_dur,
	})
	_recompute_frenzy_bonuses()


func has_frenzy(frenzy_type: int) -> bool:
	for f: Dictionary in active_frenzies:
		if int(f.get("type", 0)) == frenzy_type and float(f.get("remaining", 0.0)) > 0.0:
			return true
	return false


func tick(dt: float) -> void:
	if dt <= 0.0:
		return

	ledger.tick(dt)

	# Active Frenzies countdown
	if not active_frenzies.is_empty():
		var expired: bool = false
		var i: int = active_frenzies.size() - 1
		while i >= 0:
			var rem: float = float(active_frenzies[i].get("remaining", 0.0)) - dt
			if rem <= 0.0:
				active_frenzies.remove_at(i)
				expired = true
			else:
				active_frenzies[i]["remaining"] = rem
			i -= 1
		if expired:
			_recompute_frenzy_bonuses()

	# Team Hype countdown
	if team_hype_timer > 0.0:
		team_hype_timer = maxf(0.0, team_hype_timer - dt)
		if team_hype_timer <= 0.0:
			team_hype_tier = 0
			_frenzy_dirty = true

	if _frenzy_dirty:
		_frenzy_dirty = false
		_recompute_frenzy_bonuses()

	# Gentle Rally Fever decay only after 6 seconds without hits/swings
	_rally_idle_timer += dt
	if _rally_idle_timer > 6.0 and rally_fever > 1.0:
		rally_fever = maxf(1.0, rally_fever - dt * 0.25)


func _recompute_frenzy_bonuses() -> void:
	var golden_mult: float = 1.0 + 0.35 * float(get_level("asc_golden_age"))
	cached_frenzy_scrap_mult = 1.0
	cached_frenzy_swing_mult = 1.0
	cached_frenzy_crater_mult = 1.0
	cached_ball_storm_bonus = 0
	for f: Dictionary in active_frenzies:
		match int(f.get("type", 0)):
			VoxelTypes.FrenzyType.DEMOLITION_FRENZY:
				cached_frenzy_scrap_mult *= 7.0 * golden_mult
			VoxelTypes.FrenzyType.BALL_STORM:
				cached_ball_storm_bonus += 15
			VoxelTypes.FrenzyType.CRATER_JACKPOT:
				cached_frenzy_crater_mult *= 1.85
				cached_frenzy_scrap_mult *= 3.0 * golden_mult
			VoxelTypes.FrenzyType.SLUGGER_FEVER:
				cached_frenzy_swing_mult *= 50.0 * golden_mult


func _scaled_cost_map(entry: Dictionary, owned: int, count: int) -> Dictionary:
	var base_map: Dictionary = entry.get("costs", {})
	var growth: float = float(entry.get("growth", 1.20))
	var id: String = str(entry.get("id", ""))
	var is_expand: bool = id.begins_with("exp_plot_tier_")
	var out: Dictionary = {}
	for k: Variant in base_map.keys():
		var cur_id: String = str(k)
		var base_c: float = float(base_map[k])
		if is_expand:
			base_c = maxf(1.0 if cur_id != "scrap" else 1000.0, base_c * cached_expand_discount)
		var tot: float = BigNumScript.cost_of_n(base_c, growth, owned, count)
		if ledger.get_account(cur_id).integer_only:
			tot = ceil(tot)
		out[cur_id] = tot
	return out


func _is_entry_unlocked(entry: Dictionary) -> bool:
	var id: String = str(entry.get("id", ""))
	if id == "exp_plot_tier_2" and plot_tier_unlocked < 1:
		return false
	if id == "exp_plot_tier_3" and plot_tier_unlocked < 2:
		return false
	var req_cur: String = str(entry.get("req_currency", ""))
	if not req_cur.is_empty() and not ledger.is_unlocked(req_cur):
		return false
	var req_id: String = str(entry.get("req_id", ""))
	if not req_id.is_empty() and get_level(req_id) <= 0:
		return false
	var req_stage: int = int(entry.get("req_stage", 0))
	if req_stage > 0 and highest_stage_cleared < req_stage:
		return false
	var req_asc: int = int(entry.get("req_asc", 0))
	if req_asc > 0 and total_ascensions < req_asc:
		return false
	var req_pa: int = int(entry.get("req_post_asc_stage", 0))
	if req_pa > 0 and highest_post_asc_stage < req_pa:
		return false
	if get_level(id) > 0:
		return true
	var req_scrap: float = float(entry.get("unlock_scrap", 0.0))
	if req_scrap <= 0.0:
		return true
	return lifetime_scrap >= req_scrap * 0.5 or scrap >= req_scrap * 0.5


func get_currency_balance(currency: String) -> float:
	return ledger.get_balance(currency)


func get_refinery_quote(id: String) -> Dictionary:
	var entry: Dictionary = EconomyCatalogScript.get_entry(id)
	if entry.is_empty() or not bool(entry.get("is_refinery", false)):
		return {"ok": false, "can_afford": false, "unlocked": false, "costs": {}, "grants": {}}
	var count_done: int = int(refinery_counts.get(id, 0))
	var unlocked: bool = _is_entry_unlocked(entry)
	var cost_map: Dictionary = _scaled_cost_map(entry, count_done, 1)
	var can_aff: bool = unlocked and ledger.can_afford(cost_map)
	return {
		"ok": can_aff,
		"id": id,
		"count": 1,
		"owned": count_done,
		"costs": cost_map,
		"grants": entry.get("grants", {}).duplicate(),
		"can_afford": can_aff,
		"unlocked": unlocked,
		"maxed": false,
		"currency": str(entry.get("currency", "scrap")),
		"cost": float(cost_map.get(str(entry.get("currency", "scrap")), 0.0)),
	}


func try_buy_refinery(id: String) -> Dictionary:
	var q: Dictionary = get_refinery_quote(id)
	if not bool(q.get("can_afford", false)):
		return {"ok": false, "id": id, "costs": q.get("costs", {}), "grants": {}, "unlocked_events": []}
	var cost_map: Dictionary = q["costs"]
	if not ledger.spend(cost_map):
		return {"ok": false, "id": id, "costs": cost_map, "grants": {}, "unlocked_events": []}

	var grants: Dictionary = q["grants"]
	var credited: Dictionary = {}
	for k: Variant in grants.keys():
		var out_cur: String = str(k)
		var out_amt: float = float(grants[k]) * cached_prestige_refinery_mult
		credited[out_cur] = ledger.grant_raw(out_cur, out_amt, "refinery")

	refinery_counts[id] = int(refinery_counts.get(id, 0)) + 1
	total_refinery_transmutes += 1
	var unlocked_events: Array[Dictionary] = evaluate_currency_unlocks()
	recompute_stats()
	return {
		"ok": true,
		"id": id,
		"bought": 1,
		"costs": cost_map,
		"grants": credited,
		"new_level": int(refinery_counts[id]),
		"total_transmutes": total_refinery_transmutes,
		"unlocked_events": unlocked_events,
	}


func get_buy_quote(id: String, mode: int = BUY_MODE_ONE) -> Dictionary:
	var entry: Dictionary = EconomyCatalogScript.get_entry(id)
	if entry.is_empty():
		return {"ok": false, "count": 0, "cost": 0.0, "scrap_cost": 0.0, "costs": {}, "can_afford": false, "maxed": false, "unlocked": false}
	if bool(entry.get("is_refinery", false)):
		return get_refinery_quote(id)

	var owned: int = get_level(id)
	var max_lv: int = int(entry.get("max_level", 0))
	var maxed: bool = (max_lv > 0 and owned >= max_lv)
	var unlocked: bool = _is_entry_unlocked(entry)
	var primary_cur: String = str(entry.get("currency", "scrap"))
	var growth: float = float(entry.get("growth", 1.20))

	if maxed:
		return {
			"ok": false,
			"id": id,
			"count": 0,
			"cost": 0.0,
			"scrap_cost": 0.0,
			"costs": {},
			"can_afford": false,
			"maxed": true,
			"unlocked": true,
			"currency": primary_cur,
			"owned": owned,
			"max_level": max_lv,
		}

	var remaining_cap: int = (max_lv - owned) if max_lv > 0 else 1000
	var count: int = 1
	if mode == BUY_MODE_TEN:
		count = mini(10, remaining_cap)
	elif mode == BUY_MODE_HUNDRED:
		count = mini(100, remaining_cap)
	elif mode == BUY_MODE_NEXT_MILESTONE:
		var target_lv: int = BalanceConfigScript.get_next_milestone_target(owned, max_lv)
		count = mini(maxi(1, target_lv - owned), remaining_cap)
	elif mode <= 0:
		var max_aff: int = remaining_cap
		var base_map: Dictionary = entry.get("costs", {})
		var is_expand: bool = id.begins_with("exp_plot_tier_")
		for k: Variant in base_map.keys():
			var cur_id: String = str(k)
			var base_c: float = float(base_map[k])
			if is_expand:
				base_c = maxf(1.0 if cur_id != "scrap" else 1000.0, base_c * cached_expand_discount)
			var bal: float = ledger.get_balance(cur_id)
			var aff_k: int = BigNumScript.max_affordable(base_c, growth, owned, bal, remaining_cap)
			max_aff = mini(max_aff, aff_k)
		count = maxi(1, max_aff)
	else:
		count = mini(mode, remaining_cap)

	var cost_map: Dictionary = _scaled_cost_map(entry, owned, count)
	var can_afford: bool = unlocked and count > 0 and ledger.can_afford(cost_map)
	var primary_cost: float = float(cost_map.get(primary_cur, 0.0))
	var extra_scrap: float = float(cost_map.get("scrap", 0.0)) if primary_cur != "scrap" else 0.0
	return {
		"ok": can_afford,
		"id": id,
		"count": count,
		"cost": primary_cost,
		"scrap_cost": extra_scrap,
		"costs": cost_map,
		"can_afford": can_afford,
		"maxed": false,
		"unlocked": unlocked,
		"currency": primary_cur,
		"owned": owned,
		"max_level": max_lv,
	}


func try_buy(id: String, mode: int = BUY_MODE_ONE) -> Dictionary:
	var entry: Dictionary = EconomyCatalogScript.get_entry(id)
	if bool(entry.get("is_refinery", false)):
		return try_buy_refinery(id)

	var q: Dictionary = get_buy_quote(id, mode)
	if not bool(q.get("can_afford", false)):
		return {
			"ok": false,
			"id": id,
			"bought": 0,
			"cost": float(q.get("cost", 0.0)),
			"scrap_cost": float(q.get("scrap_cost", 0.0)),
			"costs": q.get("costs", {}),
			"new_level": get_level(id),
			"currency": str(q.get("currency", "scrap")),
			"plot_tier_changed": false,
			"new_plot_tier": plot_tier_unlocked,
		}

	var count: int = int(q["count"])
	var cost_map: Dictionary = q["costs"]
	if not ledger.spend(cost_map):
		return {
			"ok": false,
			"id": id,
			"bought": 0,
			"cost": float(q.get("cost", 0.0)),
			"costs": cost_map,
			"new_level": get_level(id),
			"currency": str(q.get("currency", "scrap")),
			"plot_tier_changed": false,
			"new_plot_tier": plot_tier_unlocked,
		}

	var new_lv: int = get_level(id) + count
	levels[id] = new_lv

	var unit_id: int = int(entry.get("unit_id", -1))
	if unit_id >= 0 and unit_id < unit_counts.size():
		unit_counts[unit_id] = new_lv

	var old_tier: int = plot_tier_unlocked
	if id == "exp_plot_tier_1":
		plot_tier_unlocked = maxi(plot_tier_unlocked, 1)
	elif id == "exp_plot_tier_2":
		plot_tier_unlocked = maxi(plot_tier_unlocked, 2)
	elif id == "exp_plot_tier_3":
		plot_tier_unlocked = maxi(plot_tier_unlocked, 3)
	elif id == "exp_auto_advance":
		auto_advance_enabled = true

	recompute_stats()
	return {
		"ok": true,
		"id": id,
		"bought": count,
		"cost": float(q["cost"]),
		"scrap_cost": float(q.get("scrap_cost", 0.0)),
		"costs": cost_map,
		"new_level": new_lv,
		"currency": str(q["currency"]),
		"plot_tier_changed": (plot_tier_unlocked != old_tier),
		"new_plot_tier": plot_tier_unlocked,
	}


func has_any_affordable_upgrade() -> bool:
	if scrap + 1e-6 >= _min_scrap_upgrade_cost:
		return true
	if ledger.is_unlocked("shards") and core_shards >= _min_shard_upgrade_cost:
		return true
	if ledger.is_unlocked("essence") and essence + 1e-6 >= _min_essence_upgrade_cost:
		return true
	if ledger.is_unlocked("permits") and demolition_permits >= _min_permit_upgrade_cost:
		return true
	if ledger.is_unlocked("relics") and relics >= _min_relic_upgrade_cost:
		return true
	return false


func _evolution_cost_map(node: Dictionary) -> Dictionary:
	var cost_map: Dictionary = {}
	var disc: float = clampf(cached_prestige_evo_discount, 0.50, 1.0)
	var c_scrap: float = float(node.get("cost_scrap", 0.0))
	var c_essence: float = float(node.get("cost_essence", 0.0))
	var c_shards: int = int(node.get("cost_shards", 0))
	if c_scrap > 0.0:
		cost_map["scrap"] = floor(c_scrap * disc)
	if c_essence > 0.0:
		cost_map["essence"] = floor(c_essence * disc)
	if c_shards > 0:
		cost_map["shards"] = float(maxi(1, int(round(float(c_shards) * disc))))
	return cost_map


func is_evolution_unlocked(evo_id: String) -> bool:
	if evo_id.is_empty():
		return false
	return evolutions_unlocked.has(evo_id)


func can_unlock_evolution(evo_id: String) -> bool:
	var node: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	if node.is_empty() or is_evolution_unlocked(evo_id):
		return false
	var parent_id: String = str(node.get("parent_id", ""))
	if not parent_id.is_empty() and not is_evolution_unlocked(parent_id):
		return false
	var cost_map: Dictionary = _evolution_cost_map(node)
	return ledger.can_afford(cost_map)


func try_unlock_evolution(evo_id: String) -> bool:
	if not can_unlock_evolution(evo_id):
		return false
	var node: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	var cost_map: Dictionary = _evolution_cost_map(node)
	if not cost_map.is_empty() and not ledger.spend(cost_map):
		return false
	evolutions_unlocked.append(evo_id)
	var elem_key: String = str(int(node.get("element", 0)))
	var cur_id: String = str(active_evolutions.get(elem_key, ""))
	var cur_tier: int = int(ProjectileEvolutionScript.get_node(cur_id).get("tier", 0)) if not cur_id.is_empty() else 0
	var new_tier: int = int(node.get("tier", 1))
	if cur_id.is_empty() or new_tier >= cur_tier:
		active_evolutions[elem_key] = evo_id
	recompute_stats()
	return true


func select_evolution(evo_id: String) -> bool:
	if not ProjectileEvolutionScript.is_valid_id(evo_id) or not is_evolution_unlocked(evo_id):
		return false
	var node: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	active_evolutions[str(int(node.get("element", 0)))] = evo_id
	return true


func get_active_evolution_id(elem_id: int) -> String:
	var evo_id: String = str(active_evolutions.get(str(elem_id), ""))
	if evo_id.is_empty() or not is_evolution_unlocked(evo_id):
		return ""
	return evo_id


func get_active_evolution_spec(elem_id: int) -> Dictionary:
	var evo_id: String = get_active_evolution_id(elem_id)
	if evo_id.is_empty():
		return {}
	return ProjectileEvolutionScript.get_node(evo_id)


# --- Milestone 6: Boss Megastructure Defeats & Permanent Unlocks ---

func is_boss_defeated(boss_id: String) -> bool:
	if boss_id.is_empty():
		return false
	return bosses_defeated.has(boss_id)


func record_boss_defeat(boss_id: String, clear_sec: float) -> Dictionary:
	var bid: String = boss_id.strip_edges()
	if not VALID_BOSS_IDS.has(bid):
		return {"ok": false, "boss_id": bid, "first_defeat": false, "new_record": false, "best_sec": 0.0, "defeats": 0}
	var clamped_sec: float = clampf(clear_sec if not (is_nan(clear_sec) or is_inf(clear_sec)) else 0.0, 0.0, 86400.0)
	var first_defeat: bool = not bosses_defeated.has(bid)
	if first_defeat:
		bosses_defeated.append(bid)

	var prev_v: Variant = boss_records.get(bid, {})
	var prev: Dictionary = (prev_v as Dictionary) if prev_v is Dictionary else {}
	var prev_best: float = float(prev.get("best_sec", 0.0))
	var defeats: int = maxi(0, int(prev.get("defeats", 0))) + 1
	var new_record: bool = false
	var best_sec: float = prev_best
	if clamped_sec > 0.0 and (prev_best <= 0.0 or clamped_sec < prev_best):
		best_sec = clamped_sec
		new_record = true
	boss_records[bid] = {
		"best_sec": best_sec,
		"defeats": defeats,
	}
	recompute_stats()
	return {
		"ok": true,
		"boss_id": bid,
		"first_defeat": first_defeat,
		"new_record": new_record,
		"best_sec": best_sec,
		"defeats": defeats,
		"bonuses": get_boss_unlock_bonuses(),
	}


func get_boss_unlock_bonuses() -> Dictionary:
	return {
		"collapse_scrap_mult": 1.15 if is_boss_defeated("iron_cathedral") else 1.0,
		"crew_output_mult": 1.15 if is_boss_defeated("walking_foundry") else 1.0,
		"reaction_mult": 1.20 if is_boss_defeated("frozen_leviathan") else 1.0,
		"sweet_spot_mult": 1.15 if is_boss_defeated("clockwork_colossus") else 1.0,
		"all_scrap_mult": 1.25 if is_boss_defeated("worldbreaker") else 1.0,
		"defeated_count": bosses_defeated.size(),
	}


# --- Milestone 7: 3-Branch Prestige Skill Tree ---

func get_prestige_rank(id: String) -> int:
	if id.is_empty():
		return 0
	return maxi(0, int(prestige_ranks.get(id, 0)))


func can_buy_prestige_node(id: String) -> bool:
	var node: Dictionary = PrestigeTreeScript.get_node(id)
	if node.is_empty():
		return false
	var cur_rk: int = get_prestige_rank(id)
	if cur_rk >= int(node.get("max_rank", 1)):
		return false
	var parent_id: String = str(node.get("parent_id", ""))
	if not parent_id.is_empty() and get_prestige_rank(parent_id) <= 0:
		return false
	var cost: int = PrestigeTreeScript.get_node_cost(id, cur_rk)
	return cost > 0 and ledger.can_afford({"permits": float(cost)})


func try_buy_prestige_node(id: String) -> bool:
	if not can_buy_prestige_node(id):
		return false
	var cur_rk: int = get_prestige_rank(id)
	var cost: int = PrestigeTreeScript.get_node_cost(id, cur_rk)
	if not ledger.spend({"permits": float(cost)}):
		return false
	prestige_ranks[id] = cur_rk + 1
	recompute_stats()
	return true


func respec_prestige_tree() -> int:
	var refunded: int = 0
	for k: Variant in prestige_ranks.keys():
		var nid: String = str(k)
		refunded += PrestigeTreeScript.get_total_invested_cost(nid, int(prestige_ranks[k]))
	prestige_ranks.clear()
	if refunded > 0:
		var acct := ledger.get_account("permits")
		acct.current += float(refunded)
		if acct.current > acct.peak_balance:
			acct.peak_balance = acct.current
		acct.unlocked = true
		acct.discovered = true
	recompute_stats()
	return refunded


func get_prestige_bonuses() -> Dictionary:
	var r_crater: int = get_prestige_rank("pt_demo_craters")
	var r_coll: int = get_prestige_rank("pt_demo_collapse")
	var r_armor: int = get_prestige_rank("pt_demo_armor")
	var r_crit: int = get_prestige_rank("pt_demo_crit")
	var r_fore: int = get_prestige_rank("pt_auto_foreman")
	var r_targ: int = get_prestige_rank("pt_auto_targeting")
	var r_off: int = get_prestige_rank("pt_auto_offline")
	var r_ref: int = get_prestige_rank("pt_auto_refinery")
	var r_chg: int = get_prestige_rank("pt_elem_charges")
	var r_comp: int = get_prestige_rank("pt_elem_compound")
	var r_disc: int = get_prestige_rank("pt_elem_evo_disc")
	var r_inf: int = get_prestige_rank("pt_elem_infusion")
	return {
		"crater_mult": 1.0 + 0.10 * float(r_crater),
		"collapse_scrap_mult": 1.0 + 0.25 * float(r_coll),
		"armor_dmg_mult": 1.0 + 0.20 * float(r_armor),
		"crit_chance": clampf(0.12 * float(r_crit), 0.0, 0.75),
		"crit_mult": 2.5,
		"foreman_unlocked": (total_ascensions >= 1 or r_fore > 0),
		"crew_efficiency_mult": 1.0 + 0.15 * float(r_targ),
		"offline_rate_mult": 1.0 + 0.20 * float(r_off),
		"offline_cap_hours_bonus": 2.0 * float(r_off),
		"auto_refinery_unlocked": (r_ref > 0),
		"refinery_yield_mult": 1.0 + 0.15 * float(r_ref),
		"bat_charge_bonus": r_chg,
		"reaction_mult": 1.0 + 0.25 * float(r_comp),
		"evo_cost_mult": clampf(1.0 - 0.10 * float(r_disc), 0.50, 1.0),
		"starting_elem_charge": r_inf,
		"elem_dmg_mult": 1.0 + 0.20 * float(r_inf),
		"total_ranks": r_crater + r_coll + r_armor + r_crit + r_fore + r_targ + r_off + r_ref + r_chg + r_comp + r_disc + r_inf,
	}


# --- Milestone 8: 5-Slot Equipment & Boss Legendaries ---

func grant_equipment(item_id: String) -> bool:
	var iid: String = item_id.strip_edges()
	if not EquipmentSystemScript.is_valid_id(iid) or equipment_owned.has(iid):
		return false
	equipment_owned.append(iid)
	var item: Dictionary = EquipmentSystemScript.get_item(iid)
	var slot: String = str(item.get("slot", ""))
	if not slot.is_empty():
		var cur_id: String = get_equipped_item(slot)
		if cur_id.is_empty():
			equipped_gear[slot] = iid
		elif str(item.get("rarity", "")) == "legendary":
			var cur_item: Dictionary = EquipmentSystemScript.get_item(cur_id)
			if str(cur_item.get("rarity", "")) != "legendary":
				equipped_gear[slot] = iid
	recompute_stats()
	return true


func equip_item(item_id: String) -> bool:
	var iid: String = item_id.strip_edges()
	if not EquipmentSystemScript.is_valid_id(iid) or not equipment_owned.has(iid):
		return false
	var item: Dictionary = EquipmentSystemScript.get_item(iid)
	var slot: String = str(item.get("slot", ""))
	if slot.is_empty():
		return false
	equipped_gear[slot] = iid
	recompute_stats()
	return true


func unequip_slot(slot: String) -> bool:
	var key: String = slot.strip_edges().to_lower()
	if not EquipmentSystemScript.SLOTS.has(key) or not equipped_gear.has(key):
		return false
	equipped_gear.erase(key)
	recompute_stats()
	return true


func get_equipped_item(slot: String) -> String:
	var key: String = slot.strip_edges().to_lower()
	var iid: String = str(equipped_gear.get(key, ""))
	if iid.is_empty() or not equipment_owned.has(iid) or not EquipmentSystemScript.is_valid_id(iid):
		return ""
	return iid


func has_legendary_effect(effect_key: String) -> bool:
	if effect_key.is_empty():
		return false
	for slot: String in EquipmentSystemScript.SLOTS:
		var iid: String = get_equipped_item(slot)
		if iid.is_empty():
			continue
		var item: Dictionary = EquipmentSystemScript.get_item(iid)
		if str(item.get("effect", "")) == effect_key:
			return true
	return false


func get_equipment_bonuses() -> Dictionary:
	var bat_dmg_mult: float = 1.0
	var sweet_spot_mult: float = 1.0
	var crew_scrap_mult: float = 1.0
	var move_speed_mult: float = 1.0
	var elem_charge_bonus: int = 0
	var eq_count: int = 0
	for slot: String in EquipmentSystemScript.SLOTS:
		var iid: String = get_equipped_item(slot)
		if iid.is_empty():
			continue
		eq_count += 1
		var sb: Dictionary = EquipmentSystemScript.get_item(iid).get("stat_bonus", {})
		if sb.has("bat_dmg_mult"):
			bat_dmg_mult *= float(sb["bat_dmg_mult"])
		if sb.has("sweet_spot_mult"):
			sweet_spot_mult *= float(sb["sweet_spot_mult"])
		if sb.has("crew_scrap_mult"):
			crew_scrap_mult *= float(sb["crew_scrap_mult"])
		if sb.has("move_speed_mult"):
			move_speed_mult *= float(sb["move_speed_mult"])
		if sb.has("elem_charge_bonus"):
			elem_charge_bonus += int(sb["elem_charge_bonus"])
	return {
		"bat_dmg_mult": bat_dmg_mult,
		"sweet_spot_mult": sweet_spot_mult,
		"crew_scrap_mult": crew_scrap_mult,
		"move_speed_mult": move_speed_mult,
		"elem_charge_bonus": elem_charge_bonus,
		"equipped_count": eq_count,
		"owned_count": equipment_owned.size(),
	}


func calc_pending_permits() -> int:
	var div_lv: int = get_level("asc_permit_dividends")
	var div_mult: float = 1.0 + 0.25 * float(div_lv)
	var basis: float = maxf(lifetime_scrap, run_scrap)
	if is_nan(basis) or basis + 1e-6 < PERMIT_DIVISOR:
		return 0
	var raw_total: float = MAX_SAFE_PERMITS if is_inf(basis) else (pow(basis / PERMIT_DIVISOR, 1.0 / 3.0) * div_mult + 1e-9)
	var clamped_total: float = clampf(raw_total, 0.0, MAX_SAFE_PERMITS)
	var total_eligible: int = int(floor(clamped_total))
	return maxi(0, total_eligible - total_permits_earned)


func perform_ascension() -> Dictionary:
	var gained: int = calc_pending_permits()
	if gained <= 0:
		return {
			"ok": false,
			"permits_gained": 0,
			"total_permits": demolition_permits,
			"ascensions": total_ascensions,
			"unlocked_events": [],
		}

	total_permits_earned += gained
	total_ascensions += 1
	ledger.grant_raw("permits", float(gained), "ascension")

	var keep_elem_tree: bool = (get_level("rel_essence_memory") > 0)
	var retain_frac: float = clampf(0.30 * float(get_level("rel_essence_memory")), 0.0, 0.90)

	# Preserve Ascension Blueprints & Obsidian Relics (+ ELEM tree if Essence Memory owned)
	var preserved_levels: Dictionary = {}
	for k: Variant in levels.keys():
		var ks: String = str(k)
		if ks.begins_with("asc_") or ks.begins_with("rel_") or (keep_elem_tree and ks.begins_with("elem_")):
			preserved_levels[ks] = levels[k]
	levels = preserved_levels
	unit_counts.fill(0)

	ledger.reset_for_ascension({"essence": retain_frac})

	plot_tier_unlocked = 0
	farm_current_tier = false
	highest_post_asc_stage = 0
	first_post_asc_stages.clear()
	refinery_counts.clear()
	active_frenzies.clear()
	team_hype_timer = 0.0
	team_hype_tier = 0
	rally_fever = 1.0

	# Grant Veteran Crew Charter starter squad
	var starter_lv: int = get_level("asc_starter_squad")
	if starter_lv > 0:
		levels["crew_rookie_batter"] = starter_lv
		unit_counts[VoxelTypes.CrewUnitId.ROOKIE_BATTER] = starter_lv
		levels["crew_pitching_cannon"] = mini(2, starter_lv)
		unit_counts[VoxelTypes.CrewUnitId.PITCHING_CANNON] = mini(2, starter_lv)

	var unlocked_events: Array[Dictionary] = evaluate_currency_unlocks()
	recompute_stats()
	return {
		"ok": true,
		"permits_gained": gained,
		"total_permits": demolition_permits,
		"ascensions": total_ascensions,
		"unlocked_events": unlocked_events,
	}


func recompute_stats() -> void:
	for entry: Dictionary in EconomyCatalogScript.get_all_entries():
		var uid: int = int(entry.get("unit_id", -1))
		if uid >= 0 and uid < unit_counts.size():
			unit_counts[uid] = get_level(str(entry["id"]))

	# Elemental Mastery & Obsidian Relic caches
	cached_elem_burn_gen_bonus = get_level("elem_burn_depth")
	cached_elem_frost_mult = 2.0 + 0.30 * float(get_level("elem_frost_shatter"))
	cached_elem_arc_bonus = get_level("elem_arc_chain") * 2
	cached_elem_specialist_mult = 1.0 + 0.35 * float(get_level("elem_specialist_overclock"))
	cached_elem_bat_charge_bonus = get_level("elem_bat_reservoir") * 2
	cached_elem_magma_mult = pow(2.0, float(get_level("elem_magma_harvest")))
	cached_elem_trinity_lv = get_level("elem_trinity_overclock")
	cached_poison_unlocked = get_level("elem_poison_unlock") > 0
	cached_poison_dps_mult = 1.0 + 0.35 * float(get_level("elem_poison_corrosion"))
	cached_void_unlocked = get_level("elem_void_unlock") > 0
	cached_void_gravity_rank = get_void_gravity_rank()
	cached_echo_clone_rank = clampi(get_level("upg_echo_clone"), 0, 5)

	cached_relic_twin_pinata = get_level("rel_twin_pinata")
	cached_relic_overcharge_lv = get_level("rel_overcharge_cascade")
	cached_relic_essence_retain = clampf(0.30 * float(get_level("rel_essence_memory")), 0.0, 0.90)
	cached_relic_auto_refine_lv = get_level("rel_auto_refinery")
	cached_relic_split_bonus = get_level("rel_prism_singularity")
	cached_relic_all_yield_mult = 1.0 + 1.0 * float(get_level("rel_mythic_armory"))

	var boss_bonuses: Dictionary = get_boss_unlock_bonuses()
	var pt_bonuses: Dictionary = get_prestige_bonuses()
	var eq_bonuses: Dictionary = get_equipment_bonuses()
	cached_prestige_crit_chance = float(pt_bonuses["crit_chance"])
	cached_prestige_crit_mult = float(pt_bonuses["crit_mult"])
	cached_prestige_elem_dmg_mult = float(pt_bonuses["elem_dmg_mult"])
	cached_prestige_starting_charge = int(pt_bonuses["starting_elem_charge"])
	cached_prestige_refinery_mult = float(pt_bonuses["refinery_yield_mult"])
	cached_prestige_evo_discount = float(pt_bonuses["evo_cost_mult"])
	cached_move_speed_mult = float(eq_bonuses["move_speed_mult"])
	cached_elem_bat_charge_bonus += int(pt_bonuses["bat_charge_bonus"]) + int(eq_bonuses["elem_charge_bonus"])

	var elem_surge_lv: int = get_level("elem_reaction_surge")
	var react_meta_mult: float = float(boss_bonuses["reaction_mult"]) * float(pt_bonuses["reaction_mult"])
	cached_elem_essence_mult = (1.0 + 0.50 * float(elem_surge_lv)) * cached_relic_all_yield_mult * react_meta_mult

	var upg_balls: int = get_level("upg_max_balls")
	var asc_balls: int = get_level("asc_starter_balls") * 2
	cached_max_balls = clampi(1 + upg_balls + asc_balls, 1, VoxelTypes.MAX_SIM_BALLS)

	var dmg_lv: int = get_level("upg_ball_dmg")
	var dmg_ms: float = float(milestone_info(dmg_lv)["mult"])
	var asc_bp: int = get_level("asc_blueprint_mastery")
	var permit_dmg_mult: float = (
		1.0 + 0.15 * float(total_permits_earned)
		if total_permits_earned <= PERMIT_SOFTCAP
		else 1.0 + 15.0 + 0.75 * log(1.0 + float(total_permits_earned - PERMIT_SOFTCAP))
	)
	cached_ball_dmg = pow(1.30, float(dmg_lv)) * dmg_ms * permit_dmg_mult * float(pt_bonuses["armor_dmg_mult"])

	var bat_lv: int = get_level("upg_charge_swing")
	var bat_ms: float = float(milestone_info(bat_lv)["mult"])
	var asc_bat: int = get_level("asc_cataclysm_bat")
	cached_player_swing_mult = (
		pow(1.40, float(bat_lv))
		* bat_ms
		* (1.0 + 0.40 * float(asc_bat))
		* float(boss_bonuses["sweet_spot_mult"])
		* float(eq_bonuses["bat_dmg_mult"])
		* float(eq_bonuses["sweet_spot_mult"])
	)

	var crater_lv: int = get_level("upg_crater_radius")
	cached_crater_mult = (1.0 + 0.12 * float(crater_lv)) * (1.0 + 0.08 * float(asc_bat)) * float(pt_bonuses["crater_mult"])

	var ref_lv: int = mini(get_level("upg_scrap_magnet"), 25)
	var ref_ms: float = float(milestone_info(ref_lv)["mult"])
	var lab_lv: int = get_level("exp_elem_lab")
	var upg_scrap_mult: float = pow(1.18, float(ref_lv)) * ref_ms * (1.0 + 0.30 * float(lab_lv))
	var permit_mult: float = (1.0 + 0.50 * float(asc_bp)) * permit_scrap_bonus_mult(total_permits_earned)
	var tier_mult: float = get_plot_tier_scrap_mult(plot_tier_unlocked)
	var boss_scrap_mult: float = float(boss_bonuses["all_scrap_mult"])
	cached_scrap_mult = upg_scrap_mult * permit_mult * tier_mult * cached_relic_all_yield_mult * boss_scrap_mult

	# Push exact multiplier breakdowns into CurrencyLedger for hover tooltips
	ledger.set_multiplier_breakdown("scrap", {
		"base": 1.0,
		"upgrades": upg_scrap_mult,
		"permits": permit_mult,
		"plot_tier": tier_mult,
		"relics": cached_relic_all_yield_mult,
		"bosses": boss_scrap_mult,
		"total": cached_scrap_mult,
	})
	ledger.set_multiplier_breakdown("shards", {
		"base": 1.0,
		"relics": cached_relic_all_yield_mult,
		"total": cached_relic_all_yield_mult,
	})
	ledger.set_multiplier_breakdown("essence", {
		"base": 1.0,
		"upgrades": 1.0 + 0.50 * float(elem_surge_lv),
		"relics": cached_relic_all_yield_mult,
		"bosses": react_meta_mult,
		"total": cached_elem_essence_mult,
	})
	ledger.set_multiplier_breakdown("permits", {"base": 1.0, "total": 1.0})
	ledger.set_multiplier_breakdown("relics", {"base": 1.0, "total": 1.0})

	_recompute_secondary_stats(boss_bonuses, pt_bonuses, eq_bonuses, lab_lv, elem_surge_lv)
	_recompute_frenzy_bonuses()
	_recompute_min_upgrade_costs()


func _recompute_secondary_stats(
	boss_bonuses: Dictionary,
	pt_bonuses: Dictionary,
	eq_bonuses: Dictionary,
	lab_lv: int,
	elem_surge_lv: int
) -> void:
	var rcy_lv: int = get_level("upg_recycle_speed")
	var asc_rcy: int = get_level("asc_rapid_recycle")
	cached_recycle_cd = clampf(1.5 * pow(0.80, float(rcy_lv)) * pow(0.80, float(asc_rcy)), 0.12, 1.5)

	var asc_trn: int = get_level("asc_crew_training")
	var syn_drill: int = get_level("syn_twin_cannons")
	var rookie_bonus: float = 1.0 + 0.05 * float(syn_drill) * float(mini(50, unit_counts[VoxelTypes.CrewUnitId.ROOKIE_BATTER]))
	cached_worker_speed_mult = (
		(1.0 + 0.25 * float(asc_trn))
		* rookie_bonus
		* float(boss_bonuses["crew_output_mult"])
		* float(pt_bonuses["crew_efficiency_mult"])
		* float(eq_bonuses["crew_scrap_mult"])
	)

	var off_lv: int = get_level("exp_offline_foreman")
	cached_offline_hours = clampf(4.0 + 2.5 * float(off_lv) + float(pt_bonuses["offline_cap_hours_bonus"]), 4.0, 34.0)
	cached_offline_eff = clampf((0.60 + 0.05 * float(off_lv)) * float(pt_bonuses["offline_rate_mult"]), 0.60, 2.0)

	var syn_avl: int = get_level("syn_avalanche_bonus")
	cached_collapse_scrap_mult = (
		BalanceConfigScript.COLLAPSE_SCRAP_MULT_BASE
		+ float(syn_avl) * BalanceConfigScript.COLLAPSE_SCRAP_MULT_PER_AVALANCHE_LV
	) * float(boss_bonuses["collapse_scrap_mult"]) * float(pt_bonuses["collapse_scrap_mult"])

	var syn_thm: int = get_level("syn_thermal_forge")
	cached_reaction_scrap_mult = (
		2.5 + float(syn_thm) * 0.75 + float(lab_lv) * 0.25 + float(elem_surge_lv) * 0.5
	) * float(boss_bonuses["reaction_mult"]) * float(pt_bonuses["reaction_mult"])

	var syn_pin: int = get_level("syn_pinata_luck")
	var asc_gld: int = get_level("asc_golden_age")
	cached_frenzy_duration_mult = (1.0 + 0.20 * float(syn_pin)) * (1.0 + 0.15 * float(asc_gld)) * (1.0 + 0.40 * float(cached_relic_twin_pinata))
	cached_pinata_interval_mult = pow(0.88, float(syn_pin)) * pow(0.82, float(cached_relic_twin_pinata))

	var syn_cpt: int = get_level("syn_slugger_captain")
	cached_crew_dps_share = 0.15 + 0.15 * float(syn_cpt)

	var asc_orb: int = get_level("asc_orbital_overclock")
	cached_orbital_cd_mult = clampf(pow(0.85, float(asc_orb)), 0.35, 1.0)

	var split_proj: int = unit_counts[VoxelTypes.CrewUnitId.SPLIT_PROJECTOR]
	var asc_split: int = get_level("asc_split_overdrive")
	var split_rank: int = split_proj + asc_split * 2
	if split_rank >= 12:
		cached_split_max_mult = 10 + cached_relic_split_bonus
	elif split_rank >= 6:
		cached_split_max_mult = 5 + cached_relic_split_bonus
	elif split_rank >= 2:
		cached_split_max_mult = 3 + cached_relic_split_bonus
	else:
		cached_split_max_mult = 2 + cached_relic_split_bonus

	cached_shard_bonus = get_level("asc_shard_harvester")
	cached_expand_discount = pow(0.65, float(get_level("asc_fast_expand")))


func _recompute_min_upgrade_costs() -> void:
	_min_scrap_upgrade_cost = INF
	_min_shard_upgrade_cost = 2147483647
	_min_essence_upgrade_cost = INF
	_min_permit_upgrade_cost = 2147483647
	_min_relic_upgrade_cost = 2147483647
	for entry: Dictionary in EconomyCatalogScript.get_all_entries():
		if bool(entry.get("is_refinery", false)):
			continue
		if not _is_entry_unlocked(entry):
			continue
		var id: String = str(entry["id"])
		var owned: int = get_level(id)
		var max_lv: int = int(entry.get("max_level", 0))
		if max_lv > 0 and owned >= max_lv:
			continue
		var cost_map: Dictionary = _scaled_cost_map(entry, owned, 1)
		var primary_cur: String = str(entry.get("currency", "scrap"))
		var primary_cost: float = float(cost_map.get(primary_cur, 0.0))
		# For compound costs, only count as affordable via primary threshold if secondary currencies are met
		var sec_ok: bool = true
		for k: Variant in cost_map.keys():
			var ck: String = str(k)
			if ck != primary_cur and ledger.get_balance(ck) + 1e-6 < float(cost_map[k]):
				sec_ok = false
				break
		if not sec_ok:
			continue
		match primary_cur:
			"shards":
				_min_shard_upgrade_cost = mini(_min_shard_upgrade_cost, int(ceil(primary_cost)))
			"essence":
				if primary_cost < _min_essence_upgrade_cost:
					_min_essence_upgrade_cost = primary_cost
			"permits":
				_min_permit_upgrade_cost = mini(_min_permit_upgrade_cost, int(ceil(primary_cost)))
			"relics":
				_min_relic_upgrade_cost = mini(_min_relic_upgrade_cost, int(ceil(primary_cost)))
			_:
				if primary_cost < _min_scrap_upgrade_cost:
					_min_scrap_upgrade_cost = primary_cost


func to_dict() -> Dictionary:
	return {
		"version": 3,
		"ledger": ledger.to_dict(),
		"scrap": scrap,
		"lifetime_scrap": lifetime_scrap,
		"run_scrap": run_scrap,
		"core_shards": core_shards,
		"demolition_permits": demolition_permits,
		"total_permits_earned": total_permits_earned,
		"total_ascensions": total_ascensions,
		"highest_stage_cleared": highest_stage_cleared,
		"highest_post_asc_stage": highest_post_asc_stage,
		"first_clear_stages": first_clear_stages.duplicate(true),
		"first_post_asc_stages": first_post_asc_stages.duplicate(true),
		"refinery_counts": refinery_counts.duplicate(true),
		"total_refinery_transmutes": total_refinery_transmutes,
		"plot_tier_unlocked": plot_tier_unlocked,
		"farm_current_tier": farm_current_tier,
		"auto_advance_enabled": auto_advance_enabled,
		"contracts_enabled": contracts_enabled,
		"hide_contract_offers": hide_contract_offers,
		"stage_records": stage_records.duplicate(true),
		"avg_clear_sec": avg_clear_sec,
		"total_clears_timed": total_clears_timed,
		"best_scrap_per_sec": ledger.best_scrap_per_sec if ledger != null else 0.0,
		"cosmetic_trail_id": cosmetic_trail_id,
		"unlocked_trails": unlocked_trails.duplicate(),
		"evolutions_unlocked": evolutions_unlocked.duplicate(),
		"active_evolutions": active_evolutions.duplicate(true),
		"bosses_defeated": bosses_defeated.duplicate(),
		"boss_records": boss_records.duplicate(true),
		"prestige_ranks": prestige_ranks.duplicate(true),
		"foreman_config": AutoForemanScript.sanitize_config(foreman_config),
		"equipment_owned": equipment_owned.duplicate(),
		"equipped_gear": equipped_gear.duplicate(true),
		"collection": collection.to_dict() if collection != null else {},
		"settings": {
			"damage_number_density": damage_number_density,
			"camera_shake_scale": camera_shake_scale,
			"colorblind_mode": colorblind_mode,
			"cinematics_enabled": cinematics_enabled,
		},
		"ema_scrap_per_sec": ema_scrap_per_sec,
		"levels": levels.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	if d.is_empty():
		return
	ledger.reset_all()

	var saved_ledger: Variant = d.get("ledger", null)
	if saved_ledger is Dictionary and not (saved_ledger as Dictionary).is_empty():
		ledger.from_dict(saved_ledger as Dictionary)
	else:
		# Seamless schema v1 -> v2 migration
		var s_acct := ledger.get_account("scrap")
		s_acct.current = maxf(0.0, float(d.get("scrap", 0.0)))
		s_acct.lifetime_earned = maxf(s_acct.current, float(d.get("lifetime_scrap", s_acct.current)))
		s_acct.run_earned = maxf(0.0, float(d.get("run_scrap", s_acct.current)))
		s_acct.ema_rate = maxf(0.0, float(d.get("ema_scrap_per_sec", 0.0)))
		s_acct.unlocked = true
		s_acct.discovered = true

		var sh_val: int = maxi(0, int(d.get("core_shards", 0)))
		if sh_val > 0:
			var sh_acct := ledger.get_account("shards")
			sh_acct.current = float(sh_val)
			sh_acct.lifetime_earned = float(sh_val)
			sh_acct.unlocked = true
			sh_acct.discovered = true

		var prm_val: int = maxi(0, int(d.get("demolition_permits", 0)))
		var asc_val: int = maxi(0, int(d.get("total_ascensions", 0)))
		if prm_val > 0 or asc_val > 0:
			var p_acct := ledger.get_account("permits")
			p_acct.current = float(prm_val)
			p_acct.lifetime_earned = float(maxi(prm_val, int(d.get("total_permits_earned", prm_val))))
			p_acct.unlocked = true
			p_acct.discovered = true

	total_permits_earned = maxi(demolition_permits, int(d.get("total_permits_earned", demolition_permits)))
	total_ascensions = maxi(0, int(d.get("total_ascensions", 0)))
	highest_stage_cleared = maxi(0, int(d.get("highest_stage_cleared", 0)))
	highest_post_asc_stage = maxi(0, int(d.get("highest_post_asc_stage", 0)))
	total_refinery_transmutes = maxi(0, int(d.get("total_refinery_transmutes", 0)))
	plot_tier_unlocked = clampi(int(d.get("plot_tier_unlocked", 0)), 0, 3)
	farm_current_tier = bool(d.get("farm_current_tier", false))
	auto_advance_enabled = bool(d.get("auto_advance_enabled", true))
	contracts_enabled = bool(d.get("contracts_enabled", true))
	hide_contract_offers = bool(d.get("hide_contract_offers", false))

	stage_records.clear()
	var sr_v: Variant = d.get("stage_records", {})
	if sr_v is Dictionary:
		for k: Variant in (sr_v as Dictionary).keys():
			var ks: String = str(k)
			var val: Variant = (sr_v as Dictionary)[k]
			if val is Dictionary:
				var vd: Dictionary = val as Dictionary
				stage_records[ks] = {
					"best_sec": maxf(0.0, float(vd.get("best_sec", 0.0))),
					"last_sec": maxf(0.0, float(vd.get("last_sec", vd.get("best_sec", 0.0)))),
					"clears": maxi(0, int(vd.get("clears", 1))),
				}
			elif val is float or val is int:
				var fval: float = maxf(0.0, float(val))
				if fval > 0.0:
					stage_records[ks] = {"best_sec": fval, "last_sec": fval, "clears": 1}
	avg_clear_sec = maxf(0.0, float(d.get("avg_clear_sec", 0.0)))
	total_clears_timed = maxi(0, int(d.get("total_clears_timed", 0)))
	if ledger != null and d.has("best_scrap_per_sec"):
		ledger.best_scrap_per_sec = maxf(ledger.best_scrap_per_sec, maxf(0.0, float(d.get("best_scrap_per_sec", 0.0))))

	unlocked_trails = ["default"]
	var ut_v: Variant = d.get("unlocked_trails", [])
	if ut_v is Array:
		for item: Variant in (ut_v as Array):
			var tid: String = str(item).strip_edges()
			if _is_valid_trail_id(tid) and not unlocked_trails.has(tid):
				unlocked_trails.append(tid)
	var saved_tid: String = str(d.get("cosmetic_trail_id", "default")).strip_edges()
	cosmetic_trail_id = saved_tid if (_is_valid_trail_id(saved_tid) and unlocked_trails.has(saved_tid)) else "default"
	_load_m5_m6_collections(d)

	var m4_cfg_v: Variant = d.get("settings", {})
	var m4_cfg: Dictionary = (m4_cfg_v as Dictionary) if m4_cfg_v is Dictionary else {}
	damage_number_density = clampi(int(m4_cfg.get("damage_number_density", d.get("damage_number_density", 2))), 0, 2)
	camera_shake_scale = clampf(float(m4_cfg.get("camera_shake_scale", d.get("camera_shake_scale", 1.0))), 0.0, 1.0)
	colorblind_mode = bool(m4_cfg.get("colorblind_mode", d.get("colorblind_mode", false)))
	cinematics_enabled = bool(m4_cfg.get("cinematics_enabled", d.get("cinematics_enabled", true)))

	first_clear_stages.clear()
	var fcs: Variant = d.get("first_clear_stages", {})
	if fcs is Dictionary:
		for k: Variant in (fcs as Dictionary).keys():
			first_clear_stages[int(str(k))] = true

	first_post_asc_stages.clear()
	var fpas: Variant = d.get("first_post_asc_stages", {})
	if fpas is Dictionary:
		for k: Variant in (fpas as Dictionary).keys():
			first_post_asc_stages[int(str(k))] = true

	refinery_counts.clear()
	var rc: Variant = d.get("refinery_counts", {})
	if rc is Dictionary:
		for k: Variant in (rc as Dictionary).keys():
			refinery_counts[str(k)] = maxi(0, int((rc as Dictionary)[k]))

	levels.clear()
	var saved_lv: Variant = d.get("levels", {})
	if saved_lv is Dictionary:
		for k: Variant in (saved_lv as Dictionary).keys():
			levels[str(k)] = maxi(0, int((saved_lv as Dictionary)[k]))

	active_frenzies.clear()
	team_hype_timer = 0.0
	team_hype_tier = 0
	rally_fever = 1.0
	evaluate_currency_unlocks()
	recompute_stats()


func _load_m5_m6_collections(d: Dictionary) -> void:
	evolutions_unlocked.clear()
	active_evolutions.clear()
	var ev_u_v: Variant = d.get("evolutions_unlocked", [])
	if ev_u_v is Array:
		for item: Variant in (ev_u_v as Array):
			var eid: String = str(item).strip_edges()
			if ProjectileEvolutionScript.is_valid_id(eid) and not evolutions_unlocked.has(eid):
				evolutions_unlocked.append(eid)
	var ev_a_v: Variant = d.get("active_evolutions", {})
	if ev_a_v is Dictionary:
		for k: Variant in (ev_a_v as Dictionary).keys():
			var eid: String = str((ev_a_v as Dictionary)[k]).strip_edges()
			if ProjectileEvolutionScript.is_valid_id(eid) and evolutions_unlocked.has(eid):
				var node: Dictionary = ProjectileEvolutionScript.get_node(eid)
				active_evolutions[str(int(node.get("element", 0)))] = eid

	bosses_defeated.clear()
	boss_records.clear()
	var bd_v: Variant = d.get("bosses_defeated", [])
	if bd_v is Array:
		for item: Variant in (bd_v as Array):
			var bid: String = str(item).strip_edges()
			if VALID_BOSS_IDS.has(bid) and not bosses_defeated.has(bid):
				bosses_defeated.append(bid)
	var br_v: Variant = d.get("boss_records", {})
	if br_v is Dictionary:
		for k: Variant in (br_v as Dictionary).keys():
			var bid: String = str(k).strip_edges()
			var rec_v: Variant = (br_v as Dictionary)[k]
			if not VALID_BOSS_IDS.has(bid) or not (rec_v is Dictionary):
				continue
			var rec: Dictionary = rec_v as Dictionary
			var bsec: float = float(rec.get("best_sec", 0.0))
			if is_nan(bsec) or is_inf(bsec):
				bsec = 0.0
			var def_cnt: int = maxi(0, int(rec.get("defeats", 0)))
			boss_records[bid] = {
				"best_sec": clampf(bsec, 0.0, 86400.0),
				"defeats": def_cnt,
			}
			if def_cnt > 0 and not bosses_defeated.has(bid):
				bosses_defeated.append(bid)

	prestige_ranks.clear()
	var pr_v: Variant = d.get("prestige_ranks", {})
	if pr_v is Dictionary:
		for k: Variant in (pr_v as Dictionary).keys():
			var nid: String = str(k).strip_edges()
			if not PrestigeTreeScript.is_valid_id(nid):
				continue
			var node: Dictionary = PrestigeTreeScript.get_node(nid)
			var rk: int = clampi(int((pr_v as Dictionary)[k]), 0, int(node.get("max_rank", 1)))
			if rk > 0:
				prestige_ranks[nid] = rk
	var fc_v: Variant = d.get("foreman_config", {})
	foreman_config = AutoForemanScript.sanitize_config(fc_v as Dictionary if fc_v is Dictionary else {})
	_load_m8_collections(d)


func _load_m8_collections(d: Dictionary) -> void:
	equipment_owned.clear()
	equipped_gear.clear()
	var eo_v: Variant = d.get("equipment_owned", [])
	if eo_v is Array:
		for item: Variant in (eo_v as Array):
			var iid: String = str(item).strip_edges()
			if EquipmentSystemScript.is_valid_id(iid) and not equipment_owned.has(iid):
				equipment_owned.append(iid)
	var eg_v: Variant = d.get("equipped_gear", {})
	if eg_v is Dictionary:
		for k: Variant in (eg_v as Dictionary).keys():
			var slot: String = str(k).strip_edges().to_lower()
			var iid: String = str((eg_v as Dictionary)[k]).strip_edges()
			if not EquipmentSystemScript.SLOTS.has(slot) or not equipment_owned.has(iid):
				continue
			var spec: Dictionary = EquipmentSystemScript.get_item(iid)
			if str(spec.get("slot", "")) == slot:
				equipped_gear[slot] = iid
	if collection == null:
		collection = CollectionTrackerScript.new()
	var col_v: Variant = d.get("collection", {})
	collection.from_dict(col_v as Dictionary if col_v is Dictionary else {})
