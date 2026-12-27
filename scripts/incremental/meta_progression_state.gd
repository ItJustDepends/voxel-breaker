class_name MetaProgressionState
extends RefCounted

## Permanent cross-Ascension meta-progression state owned by EconomyState:
## M4 Stage Personal Records & Cosmetic Trails
## M5 Projectile Evolution Trees
## M6 Boss Megastructure Defeats & Permanent Unlocks
## M7 3-Branch Prestige Skill Tree & Programmable Auto-Foreman Config
## M8 5-Slot Equipment, Boss Legendaries & Lifetime Collection Museum
## Pure RefCounted simulation module (zero Node or rendering dependencies).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const PrestigeTreeScript := preload("res://scripts/incremental/prestige_tree.gd")
const AutoForemanScript := preload("res://scripts/incremental/auto_foreman.gd")
const EquipmentSystemScript := preload("res://scripts/incremental/equipment_system.gd")
const CollectionTrackerScript := preload("res://scripts/incremental/collection_tracker.gd")
const CharacterSystemScript := preload("res://scripts/incremental/character_system.gd")
const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const CrewRosterSystemScript := preload("res://scripts/incremental/crew_roster_system.gd")
const TrainingMasteryScript := preload("res://scripts/incremental/training_mastery.gd")

const MAX_PINNED_UPGRADES: int = 2
const MAX_BUILD_PRESETS: int = 3
const MAX_ASCENSION_HISTORY: int = 5

const VALID_BOSS_IDS: PackedStringArray = [
	"iron_cathedral",
	"walking_foundry",
	"frozen_leviathan",
	"clockwork_colossus",
	"worldbreaker",
]
const VALID_TRIAL_IDS: PackedStringArray = [
	"trial_lone_slugger",
	"trial_one_ball",
	"trial_zero_g",
	"trial_blitz_90",
	"trial_velocity_acoustics",
]

# M4: Stage Personal Records & Cosmetic Trails
var stage_records: Dictionary = {} # str(stage_idx) -> {"best_sec": float, "last_sec": float, "clears": int}
var avg_clear_sec: float = 0.0
var total_clears_timed: int = 0
var cosmetic_trail_id: String = "default"
var unlocked_trails: Array[String] = ["default"]

# M5: Projectile Evolution Trees
var evolutions_unlocked: Array[String] = []
var active_evolutions: Dictionary = {} # str(elem_id) -> evo_id

# M6: Boss Megastructures
var bosses_defeated: Array[String] = []
var boss_records: Dictionary = {} # boss_id -> {"best_sec": float, "defeats": int}

# M7: Prestige Skill Tree & Auto-Foreman Config
var prestige_ranks: Dictionary = {} # node_id -> rank (int)
var foreman_config: Dictionary = AutoForemanScript.default_config()

# M8: 5-Slot Equipment & Lifetime Collection Museum
var equipment_owned: Array[String] = []
var equipped_gear: Dictionary = {} # slot -> item_id
var collection: CollectionTrackerScript

# M10: Playable Characters & Weapon Archetypes
var characters_unlocked: Array[String] = ["slugger"]
var active_character_id: String = "slugger"

# M12: Ascension Mastery Trials (Permanent Perk Badges)
var trials_completed: Array[String] = []

# M20: Pinned Upgrades Tracker & 3-Slot Build Presets
var pinned_upgrades: Array[String] = []
var build_presets: Array[Dictionary] = []

# M22: Named Crew Roster ("Hank"!) & Ascension Run Comparison History
var crew_roster: CrewRosterSystemScript
var ascension_history: Array[Dictionary] = []

# M26: Permanent Optional Training Grounds Mastery (survives Ascensions)
var training_mastery: TrainingMasteryScript


func _init() -> void:
	collection = CollectionTrackerScript.new()
	crew_roster = CrewRosterSystemScript.new()
	training_mastery = TrainingMasteryScript.new()


func reset_all() -> void:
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
	characters_unlocked = [CharacterSystemScript.DEFAULT_CHARACTER_ID]
	active_character_id = CharacterSystemScript.DEFAULT_CHARACTER_ID
	trials_completed.clear()
	pinned_upgrades.clear()
	build_presets.clear()
	ascension_history.clear()
	if collection != null:
		collection.reset()
	if crew_roster != null:
		crew_roster.reset()
	if training_mastery != null:
		training_mastery.reset()


# --- M4: Stage Personal Records & Cosmetic Trails ---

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


static func is_valid_trail_id(trail_id: String) -> bool:
	var clean_id: String = trail_id.strip_edges()
	if clean_id.is_empty():
		return false
	return str(BalanceConfigScript.get_cosmetic_trail(clean_id).get("id", "")) == clean_id


func unlock_cosmetic_trail(trail_id: String) -> bool:
	var clean_id: String = trail_id.strip_edges()
	if not is_valid_trail_id(clean_id) or unlocked_trails.has(clean_id):
		return false
	unlocked_trails.append(clean_id)
	return true


func set_cosmetic_trail(trail_id: String) -> bool:
	var clean_id: String = trail_id.strip_edges()
	if not is_valid_trail_id(clean_id) or not is_trail_unlocked(clean_id):
		return false
	cosmetic_trail_id = clean_id
	return true


# --- M5: Projectile Evolution Trees ---

func evolution_cost_map(node: Dictionary, evo_discount: float) -> Dictionary:
	var cost_map: Dictionary = {}
	var disc: float = clampf(evo_discount, 0.50, 1.0)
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
	return not evo_id.is_empty() and evolutions_unlocked.has(evo_id)


func can_unlock_evolution(evo_id: String, ledger: Variant, evo_discount: float) -> bool:
	var node: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	if node.is_empty() or is_evolution_unlocked(evo_id):
		return false
	var parent_id: String = str(node.get("parent_id", ""))
	if not parent_id.is_empty() and not is_evolution_unlocked(parent_id):
		return false
	return ledger.can_afford(evolution_cost_map(node, evo_discount))


func try_unlock_evolution(evo_id: String, ledger: Variant, evo_discount: float) -> bool:
	if not can_unlock_evolution(evo_id, ledger, evo_discount):
		return false
	var node: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	var cost_map: Dictionary = evolution_cost_map(node, evo_discount)
	if not cost_map.is_empty() and not ledger.spend(cost_map):
		return false
	evolutions_unlocked.append(evo_id)
	var elem_key: String = str(int(node.get("element", 0)))
	var cur_id: String = str(active_evolutions.get(elem_key, ""))
	var cur_tier: int = int(ProjectileEvolutionScript.get_node(cur_id).get("tier", 0)) if not cur_id.is_empty() else 0
	if cur_id.is_empty() or int(node.get("tier", 1)) >= cur_tier:
		active_evolutions[elem_key] = evo_id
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
	return {} if evo_id.is_empty() else ProjectileEvolutionScript.get_node(evo_id)


# --- M6: Boss Megastructures ---

func is_boss_defeated(boss_id: String) -> bool:
	return not boss_id.is_empty() and bosses_defeated.has(boss_id)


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
	boss_records[bid] = {"best_sec": best_sec, "defeats": defeats}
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


# --- M7: 3-Branch Prestige Skill Tree ---

func get_prestige_rank(id: String) -> int:
	return 0 if id.is_empty() else maxi(0, int(prestige_ranks.get(id, 0)))


func can_buy_prestige_node(id: String, ledger: Variant) -> bool:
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


func try_buy_prestige_node(id: String, ledger: Variant) -> bool:
	if not can_buy_prestige_node(id, ledger):
		return false
	var cur_rk: int = get_prestige_rank(id)
	var cost: int = PrestigeTreeScript.get_node_cost(id, cur_rk)
	if not ledger.spend({"permits": float(cost)}):
		return false
	prestige_ranks[id] = cur_rk + 1
	return true


func respec_prestige_tree(ledger: Variant) -> int:
	var refunded: int = 0
	for k: Variant in prestige_ranks.keys():
		refunded += PrestigeTreeScript.get_total_invested_cost(str(k), int(prestige_ranks[k]))
	prestige_ranks.clear()
	if refunded > 0:
		var acct: Variant = ledger.get_account("permits")
		acct.current += float(refunded)
		if acct.current > acct.peak_balance:
			acct.peak_balance = acct.current
		acct.unlocked = true
		acct.discovered = true
	return refunded


func get_prestige_bonuses(total_ascensions: int) -> Dictionary:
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


# --- M8: 5-Slot Equipment & Boss Legendaries ---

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
	return true


func equip_item(item_id: String) -> bool:
	var iid: String = item_id.strip_edges()
	if not EquipmentSystemScript.is_valid_id(iid) or not equipment_owned.has(iid):
		return false
	var slot: String = str(EquipmentSystemScript.get_item(iid).get("slot", ""))
	if slot.is_empty():
		return false
	equipped_gear[slot] = iid
	return true


func unequip_slot(slot: String) -> bool:
	var key: String = slot.strip_edges().to_lower()
	if not EquipmentSystemScript.SLOTS.has(key) or not equipped_gear.has(key):
		return false
	equipped_gear.erase(key)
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
		if not iid.is_empty() and str(EquipmentSystemScript.get_item(iid).get("effect", "")) == effect_key:
			return true
	return false


func get_equipment_bonuses() -> Dictionary:
	var bat_dmg_mult: float = 1.0
	var sweet_spot_mult: float = 1.0
	var crew_scrap_mult: float = 1.0
	var move_speed_mult: float = 1.0
	var elem_charge_bonus: int = 0
	var void_max_wells_bonus: int = 0
	var void_implode_mult: float = 1.0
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
		if sb.has("void_max_wells_bonus"):
			void_max_wells_bonus += int(sb["void_max_wells_bonus"])
		if sb.has("void_implode_mult"):
			void_implode_mult *= float(sb["void_implode_mult"])
	return {
		"bat_dmg_mult": bat_dmg_mult,
		"sweet_spot_mult": sweet_spot_mult,
		"crew_scrap_mult": crew_scrap_mult,
		"move_speed_mult": move_speed_mult,
		"elem_charge_bonus": elem_charge_bonus,
		"void_max_wells_bonus": void_max_wells_bonus,
		"void_implode_mult": void_implode_mult,
		"equipped_count": eq_count,
		"owned_count": equipment_owned.size(),
	}


# --- M10: Playable Characters & Weapon Archetypes ---

func is_character_unlocked(char_id: String) -> bool:
	var cid: String = char_id.strip_edges().to_lower()
	if cid == CharacterSystemScript.DEFAULT_CHARACTER_ID:
		return true
	return characters_unlocked.has(cid)


func try_unlock_character(char_id: String, econ: Variant) -> bool:
	var cid: String = char_id.strip_edges().to_lower()
	if not CharacterSystemScript.can_unlock(cid, econ):
		return false
	var spec: Dictionary = CharacterSystemScript.get_character(cid)
	var cost_relics: int = int(spec.get("cost_relics", 0))
	if cost_relics > 0 and not econ.ledger.spend({"relics": float(cost_relics)}):
		return false
	if not characters_unlocked.has(cid):
		characters_unlocked.append(cid)
	active_character_id = cid
	return true


func select_character(char_id: String) -> bool:
	var cid: String = char_id.strip_edges().to_lower()
	if not CharacterSystemScript.is_valid_id(cid) or not is_character_unlocked(cid):
		return false
	active_character_id = cid
	return true


func get_active_character_spec() -> Dictionary:
	var spec: Dictionary = CharacterSystemScript.get_character(active_character_id)
	if spec.is_empty():
		return CharacterSystemScript.get_character(CharacterSystemScript.DEFAULT_CHARACTER_ID)
	return spec


# --- M12: Ascension Mastery Trials ---

func is_trial_completed(trial_id: String) -> bool:
	var tid: String = trial_id.strip_edges().to_lower()
	return not tid.is_empty() and trials_completed.has(tid)


func record_trial_completion(trial_id: String) -> bool:
	var tid: String = trial_id.strip_edges().to_lower()
	if not VALID_TRIAL_IDS.has(tid) or trials_completed.has(tid):
		return false
	trials_completed.append(tid)
	return true


func get_trial_bonuses() -> Dictionary:
	return {
		"manual_swing_mult": 1.35 if is_trial_completed("trial_lone_slugger") else 1.0,
		"sweet_spot_scrap_mult": 1.20 if is_trial_completed("trial_one_ball") else 1.0,
		"crater_radius_mult": 1.15 if is_trial_completed("trial_zero_g") else 1.0,
		"permit_gain_mult": 1.15 if is_trial_completed("trial_blitz_90") else 1.0,
		"reaction_power_mult": 1.20 if is_trial_completed("trial_velocity_acoustics") else 1.0,
		"completed_count": trials_completed.size(),
	}


# --- Serialization Helpers ---

func write_to_dict(out: Dictionary) -> void:
	out["stage_records"] = stage_records.duplicate(true)
	out["avg_clear_sec"] = avg_clear_sec
	out["total_clears_timed"] = total_clears_timed
	out["cosmetic_trail_id"] = cosmetic_trail_id
	out["unlocked_trails"] = unlocked_trails.duplicate()
	out["evolutions_unlocked"] = evolutions_unlocked.duplicate()
	out["active_evolutions"] = active_evolutions.duplicate(true)
	out["bosses_defeated"] = bosses_defeated.duplicate()
	out["boss_records"] = boss_records.duplicate(true)
	out["prestige_ranks"] = prestige_ranks.duplicate(true)
	out["foreman_config"] = AutoForemanScript.sanitize_config(foreman_config)
	out["equipment_owned"] = equipment_owned.duplicate()
	out["equipped_gear"] = equipped_gear.duplicate(true)
	out["collection"] = collection.to_dict() if collection != null else {}
	out["characters_unlocked"] = characters_unlocked.duplicate()
	out["active_character_id"] = active_character_id
	out["trials_completed"] = trials_completed.duplicate()
	out["pinned_upgrades"] = pinned_upgrades.duplicate()
	out["build_presets"] = build_presets.duplicate(true)
	out["crew_roster"] = crew_roster.to_dict() if crew_roster != null else {}
	out["ascension_history"] = ascension_history.duplicate(true)
	out["training_grounds"] = training_mastery.to_dict() if training_mastery != null else {}


func load_from_dict(d: Dictionary) -> void:
	_load_m4_records_and_trails(d)
	_load_m5_m6_meta(d)
	_load_m7_m8_meta(d)
	_load_m10_characters(d)
	_load_m12_trials(d)
	_load_m20_qol(d)
	_load_m22_heart(d)


static func _sanitize_asc_run(stats: Dictionary) -> Dictionary:
	var csec: float = float(stats.get("clear_sec", 0.0))
	var psps: float = float(stats.get("peak_sps", 0.0))
	return {
		"asc_num": maxi(1, int(stats.get("asc_num", 1))),
		"clear_sec": 0.0 if (is_nan(csec) or is_inf(csec)) else clampf(csec, 0.0, 864000.0),
		"buildings": maxi(0, int(stats.get("buildings", 0))),
		"max_collapse": maxi(0, int(stats.get("max_collapse", 0))),
		"peak_sps": 0.0 if (is_nan(psps) or is_inf(psps)) else maxf(0.0, psps),
		"voxels": maxi(0, int(stats.get("voxels", 0))),
	}


func record_ascension_run(stats: Dictionary) -> Dictionary:
	var rec: Dictionary = _sanitize_asc_run(stats)
	ascension_history.append(rec)
	while ascension_history.size() > MAX_ASCENSION_HISTORY:
		ascension_history.pop_front()
	return rec.duplicate(true)


func get_ascension_comparison(current_stats: Dictionary) -> Dictionary:
	var has_prev: bool = not ascension_history.is_empty()
	var prev: Dictionary = ascension_history[ascension_history.size() - 1].duplicate(true) if has_prev else {}
	return {
		"has_previous": has_prev,
		"previous": prev,
		"current": _sanitize_asc_run(current_stats),
	}


func _load_m22_heart(d: Dictionary) -> void:
	if crew_roster == null:
		crew_roster = CrewRosterSystemScript.new()
	var cr_v: Variant = d.get("crew_roster", {})
	crew_roster.from_dict(cr_v as Dictionary if cr_v is Dictionary else {})
	ascension_history.clear()
	var ah_v: Variant = d.get("ascension_history", [])
	if ah_v is Array:
		for item: Variant in (ah_v as Array):
			if ascension_history.size() >= MAX_ASCENSION_HISTORY:
				break
			if item is Dictionary:
				ascension_history.append(_sanitize_asc_run(item as Dictionary))
	if training_mastery == null:
		training_mastery = TrainingMasteryScript.new()
	var tg_v: Variant = d.get("training_grounds", {})
	training_mastery.from_dict(tg_v as Dictionary if tg_v is Dictionary else {})


func toggle_pin_upgrade(id: String) -> bool:
	var uid: String = id.strip_edges()
	var idx: int = pinned_upgrades.find(uid)
	if idx >= 0:
		pinned_upgrades.remove_at(idx)
		return false
	var entry: Dictionary = EconomyCatalogScript.get_entry(uid)
	if entry.is_empty() or bool(entry.get("is_refinery", false)) or str(entry.get("tab", "")) == "ASCEND":
		return false
	if pinned_upgrades.size() >= MAX_PINNED_UPGRADES:
		pinned_upgrades.remove_at(0)
	pinned_upgrades.append(uid)
	return true


func is_upgrade_pinned(id: String) -> bool:
	return pinned_upgrades.has(id.strip_edges())


func get_pinned_upgrades() -> Array[String]:
	return pinned_upgrades.duplicate()


func save_build_preset(slot_idx: int, econ: Variant, label: String = "") -> Dictionary:
	if slot_idx < 0 or slot_idx >= MAX_BUILD_PRESETS or econ == null:
		return {}
	while build_presets.size() < MAX_BUILD_PRESETS:
		build_presets.append({})
	var clean_lbl: String = label.strip_edges().left(24)
	if clean_lbl.is_empty():
		clean_lbl = "Preset %d (%s)" % [slot_idx + 1, active_character_id.capitalize()]
	var fc: Dictionary = AutoForemanScript.sanitize_config(foreman_config)
	var preset: Dictionary = {
		"label": clean_lbl,
		"character_id": active_character_id,
		"equipped_gear": equipped_gear.duplicate(true),
		"active_evolutions": active_evolutions.duplicate(true),
		"foreman_priority": str(fc["priority"]),
		"foreman_reserve_pct": float(fc["min_reserve_pct"]),
		"foreman_queue": (fc["purchase_queue"] as Array).duplicate(),
	}
	build_presets[slot_idx] = preset
	return preset.duplicate(true)


func apply_build_preset(slot_idx: int, econ: Variant) -> bool:
	if slot_idx < 0 or slot_idx >= build_presets.size() or econ == null:
		return false
	var p: Dictionary = build_presets[slot_idx]
	if p.is_empty():
		return false
	var cid: String = str(p.get("character_id", "")).strip_edges().to_lower()
	if CharacterSystemScript.is_valid_id(cid) and characters_unlocked.has(cid):
		active_character_id = cid
	var gear_v: Variant = p.get("equipped_gear", {})
	if gear_v is Dictionary:
		equipped_gear.clear()
		for slot_k: Variant in (gear_v as Dictionary).keys():
			var iid: String = str((gear_v as Dictionary)[slot_k]).strip_edges()
			if equipment_owned.has(iid):
				equip_item(iid)
	var evo_v: Variant = p.get("active_evolutions", {})
	if evo_v is Dictionary:
		for ek: Variant in (evo_v as Dictionary).keys():
			var eid: String = str((evo_v as Dictionary)[ek]).strip_edges()
			if is_evolution_unlocked(eid):
				select_evolution(eid)
	var next_fc: Dictionary = AutoForemanScript.sanitize_config(foreman_config)
	next_fc["priority"] = str(p.get("foreman_priority", next_fc["priority"]))
	next_fc["min_reserve_pct"] = float(p.get("foreman_reserve_pct", next_fc["min_reserve_pct"]))
	if p.has("foreman_queue") and p["foreman_queue"] is Array:
		next_fc["purchase_queue"] = (p["foreman_queue"] as Array).duplicate()
	foreman_config = AutoForemanScript.sanitize_config(next_fc)
	econ.recompute_stats()
	return true


func _load_m20_qol(d: Dictionary) -> void:
	pinned_upgrades.clear()
	var pu_v: Variant = d.get("pinned_upgrades", [])
	if pu_v is Array:
		for item: Variant in (pu_v as Array):
			if pinned_upgrades.size() >= MAX_PINNED_UPGRADES:
				break
			var uid: String = str(item).strip_edges()
			if not pinned_upgrades.has(uid) and AutoForemanScript._is_queueable_upgrade(uid):
				pinned_upgrades.append(uid)
	build_presets.clear()
	var bp_v: Variant = d.get("build_presets", [])
	if bp_v is Array:
		var arr: Array = bp_v as Array
		for i: int in range(mini(arr.size(), MAX_BUILD_PRESETS)):
			var raw_p: Variant = arr[i]
			build_presets.append((raw_p as Dictionary).duplicate(true) if raw_p is Dictionary else {})


func _load_m12_trials(d: Dictionary) -> void:
	trials_completed.clear()
	var tc_v: Variant = d.get("trials_completed", [])
	if tc_v is Array:
		for item: Variant in (tc_v as Array):
			var tid: String = str(item).strip_edges().to_lower()
			if VALID_TRIAL_IDS.has(tid) and not trials_completed.has(tid):
				trials_completed.append(tid)


func _load_m10_characters(d: Dictionary) -> void:
	characters_unlocked = [CharacterSystemScript.DEFAULT_CHARACTER_ID]
	var cu_v: Variant = d.get("characters_unlocked", [])
	if cu_v is Array:
		for item: Variant in (cu_v as Array):
			var cid: String = str(item).strip_edges().to_lower()
			if CharacterSystemScript.is_valid_id(cid) and not characters_unlocked.has(cid):
				characters_unlocked.append(cid)
	var saved_cid: String = str(d.get("active_character_id", CharacterSystemScript.DEFAULT_CHARACTER_ID)).strip_edges().to_lower()
	active_character_id = saved_cid if (CharacterSystemScript.is_valid_id(saved_cid) and characters_unlocked.has(saved_cid)) else CharacterSystemScript.DEFAULT_CHARACTER_ID


func _load_m4_records_and_trails(d: Dictionary) -> void:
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

	unlocked_trails = ["default"]
	var ut_v: Variant = d.get("unlocked_trails", [])
	if ut_v is Array:
		for item: Variant in (ut_v as Array):
			var tid: String = str(item).strip_edges()
			if is_valid_trail_id(tid) and not unlocked_trails.has(tid):
				unlocked_trails.append(tid)
	var saved_tid: String = str(d.get("cosmetic_trail_id", "default")).strip_edges()
	cosmetic_trail_id = saved_tid if (is_valid_trail_id(saved_tid) and unlocked_trails.has(saved_tid)) else "default"


func _load_m5_m6_meta(d: Dictionary) -> void:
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
			boss_records[bid] = {"best_sec": clampf(bsec, 0.0, 86400.0), "defeats": def_cnt}
			if def_cnt > 0 and not bosses_defeated.has(bid):
				bosses_defeated.append(bid)


func _load_m7_m8_meta(d: Dictionary) -> void:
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
			if str(EquipmentSystemScript.get_item(iid).get("slot", "")) == slot:
				equipped_gear[slot] = iid
	if collection == null:
		collection = CollectionTrackerScript.new()
	var col_v: Variant = d.get("collection", {})
	collection.from_dict(col_v as Dictionary if col_v is Dictionary else {})


static func migrate_legacy_ledger(ledger: Variant, d: Dictionary) -> void:
	var s_acct: Variant = ledger.get_account("scrap")
	s_acct.current = maxf(0.0, float(d.get("scrap", 0.0)))
	s_acct.lifetime_earned = maxf(s_acct.current, float(d.get("lifetime_scrap", s_acct.current)))
	s_acct.run_earned = maxf(0.0, float(d.get("run_scrap", s_acct.current)))
	s_acct.ema_rate = maxf(0.0, float(d.get("ema_scrap_per_sec", 0.0)))
	s_acct.unlocked = true
	s_acct.discovered = true

	var sh_val: int = maxi(0, int(d.get("core_shards", 0)))
	if sh_val > 0:
		var sh_acct: Variant = ledger.get_account("shards")
		sh_acct.current = float(sh_val)
		sh_acct.lifetime_earned = float(sh_val)
		sh_acct.unlocked = true
		sh_acct.discovered = true

	var prm_val: int = maxi(0, int(d.get("demolition_permits", 0)))
	var asc_val: int = maxi(0, int(d.get("total_ascensions", 0)))
	if prm_val > 0 or asc_val > 0:
		var p_acct: Variant = ledger.get_account("permits")
		p_acct.current = float(prm_val)
		p_acct.lifetime_earned = float(maxi(prm_val, int(d.get("total_permits_earned", prm_val))))
		p_acct.unlocked = true
		p_acct.discovered = true


static func milestone_info(owned: int, steps: PackedInt32Array) -> Dictionary:
	var prev_target: int = 0
	var next_target: int = steps[steps.size() - 1]
	var mult: float = 1.0
	for step_val: int in steps:
		if owned >= step_val:
			prev_target = step_val
			mult *= 2.0
		else:
			next_target = step_val
			break
	if owned >= steps[steps.size() - 1]:
		var extra: int = (owned - steps[steps.size() - 1]) / 100
		prev_target = steps[steps.size() - 1] + extra * 100
		next_target = prev_target + 100
		mult *= pow(2.0, float(extra))
	var span: int = maxi(1, next_target - prev_target)
	return {
		"prev": prev_target,
		"next": next_target,
		"ratio": clampf(float(owned - prev_target) / float(span), 0.0, 1.0),
		"mult": mult,
	}


func apply_meta_caches(econ: Variant) -> Dictionary:
	econ.cached_elem_burn_gen_bonus = econ.get_level("elem_burn_depth")
	econ.cached_elem_frost_mult = 2.0 + 0.30 * float(econ.get_level("elem_frost_shatter"))
	econ.cached_elem_arc_bonus = econ.get_level("elem_arc_chain") * 2
	econ.cached_elem_specialist_mult = 1.0 + 0.35 * float(econ.get_level("elem_specialist_overclock"))
	econ.cached_elem_bat_charge_bonus = econ.get_level("elem_bat_reservoir") * 2
	econ.cached_elem_magma_mult = pow(2.0, float(econ.get_level("elem_magma_harvest")))
	econ.cached_elem_trinity_lv = econ.get_level("elem_trinity_overclock")
	econ.cached_poison_unlocked = econ.get_level("elem_poison_unlock") > 0
	econ.cached_poison_dps_mult = 1.0 + 0.35 * float(econ.get_level("elem_poison_corrosion"))
	econ.cached_void_unlocked = econ.get_level("elem_void_unlock") > 0
	econ.cached_void_gravity_rank = econ.get_void_gravity_rank()
	econ.cached_echo_clone_rank = clampi(econ.get_level("upg_echo_clone"), 0, 5)

	econ.cached_relic_twin_pinata = econ.get_level("rel_twin_pinata")
	econ.cached_relic_overcharge_lv = econ.get_level("rel_overcharge_cascade")
	econ.cached_relic_essence_retain = clampf(0.30 * float(econ.get_level("rel_essence_memory")), 0.0, 0.90)
	econ.cached_relic_auto_refine_lv = econ.get_level("rel_auto_refinery")
	econ.cached_relic_split_bonus = econ.get_level("rel_prism_singularity")
	econ.cached_relic_all_yield_mult = 1.0 + 1.0 * float(econ.get_level("rel_mythic_armory"))

	var boss_bonuses: Dictionary = get_boss_unlock_bonuses()
	var pt_bonuses: Dictionary = get_prestige_bonuses(econ.total_ascensions)
	var eq_bonuses: Dictionary = get_equipment_bonuses()
	var char_spec: Dictionary = get_active_character_spec()
	var trial_bonuses: Dictionary = get_trial_bonuses()
	econ.cached_prestige_crit_chance = float(pt_bonuses["crit_chance"])
	econ.cached_prestige_crit_mult = float(pt_bonuses["crit_mult"])
	econ.cached_prestige_elem_dmg_mult = float(pt_bonuses["elem_dmg_mult"])
	econ.cached_prestige_starting_charge = int(pt_bonuses["starting_elem_charge"])
	econ.cached_prestige_refinery_mult = float(pt_bonuses["refinery_yield_mult"])
	econ.cached_prestige_evo_discount = float(pt_bonuses["evo_cost_mult"])
	econ.cached_move_speed_mult = float(eq_bonuses["move_speed_mult"]) * float(char_spec.get("move_speed_mult", 1.0))
	econ.cached_echo_cd_mult = clampf(float(char_spec.get("echo_cd_mult", 1.0)), 0.25, 2.0)
	econ.cached_void_max_wells_bonus = int(eq_bonuses["void_max_wells_bonus"])
	econ.cached_void_implode_mult = float(eq_bonuses["void_implode_mult"])
	econ.cached_trial_sweet_spot_scrap_mult = float(trial_bonuses["sweet_spot_scrap_mult"])
	econ.cached_trial_permit_mult = float(trial_bonuses["permit_gain_mult"])
	econ.cached_elem_bat_charge_bonus += int(pt_bonuses["bat_charge_bonus"]) + int(eq_bonuses["elem_charge_bonus"]) + int(char_spec.get("base_elem_charges", 0))
	econ.cached_elem_charges = 3 + econ.cached_elem_bat_charge_bonus
	return {"boss": boss_bonuses, "prestige": pt_bonuses, "equipment": eq_bonuses, "character": char_spec, "trials": trial_bonuses}


static func load_core_settings_and_maps(econ: Variant, d: Dictionary) -> void:
	var m4_cfg_v: Variant = d.get("settings", {})
	var m4_cfg: Dictionary = (m4_cfg_v as Dictionary) if m4_cfg_v is Dictionary else {}
	econ.damage_number_density = clampi(int(m4_cfg.get("damage_number_density", d.get("damage_number_density", 2))), 0, 2)
	econ.camera_shake_scale = clampf(float(m4_cfg.get("camera_shake_scale", d.get("camera_shake_scale", 1.0))), 0.0, 1.0)
	econ.colorblind_mode = bool(m4_cfg.get("colorblind_mode", d.get("colorblind_mode", false)))
	econ.cinematics_enabled = bool(m4_cfg.get("cinematics_enabled", d.get("cinematics_enabled", true)))

	econ.first_clear_stages.clear()
	var fcs: Variant = d.get("first_clear_stages", {})
	if fcs is Dictionary:
		for k: Variant in (fcs as Dictionary).keys():
			econ.first_clear_stages[int(str(k))] = true

	econ.first_post_asc_stages.clear()
	var fpas: Variant = d.get("first_post_asc_stages", {})
	if fpas is Dictionary:
		for k: Variant in (fpas as Dictionary).keys():
			econ.first_post_asc_stages[int(str(k))] = true

	econ.refinery_counts.clear()
	var rc: Variant = d.get("refinery_counts", {})
	if rc is Dictionary:
		for k: Variant in (rc as Dictionary).keys():
			econ.refinery_counts[str(k)] = maxi(0, int((rc as Dictionary)[k]))

	econ.levels.clear()
	var saved_lv: Variant = d.get("levels", {})
	if saved_lv is Dictionary:
		for k: Variant in (saved_lv as Dictionary).keys():
			econ.levels[str(k)] = maxi(0, int((saved_lv as Dictionary)[k]))
