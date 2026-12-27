class_name SaveSanitizer
extends RefCounted

## Strict Save Schema Validator, Sanitizer & v1 -> v2 Migrator.
## Pure static helpers (zero Node/filesystem deps) delegated by SaveManager:
## - Rejects malformed roots, unsupported schema versions, and missing/wrong-type sections.
## - Clamps NaN/Inf/negative currencies, timestamps, clear records, and over-cap upgrade levels.
## - Seamless v1 -> v2 CurrencyLedger migration.
## - Strict allowlist & ownership enforcement for Milestone 4-8 cosmetics, evolutions,
##   bosses, prestige ranks, AutoForeman config, equipment, contracts, and collection data.

const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const TrainingMasteryScript := preload("res://scripts/incremental/training_mastery.gd")

const SAVE_SCHEMA_VERSION: int = 2
const MAX_UPGRADE_LEVEL_FALLBACK: int = 100000
const MAX_CURRENCY_VALUE: float = 1e300
const MAX_UNIX_TIMESTAMP: float = 4102444800.0 # Year 2100 sanity ceiling
const MAX_STAGE_RECORDS: int = 512
const MAX_CLEAR_SEC: float = 86400.0

const CURRENCY_IDS: PackedStringArray = ["scrap", "shards", "essence", "permits", "relics"]
const INTEGER_CURRENCIES: PackedStringArray = ["shards", "permits", "relics"]
const VALID_COSMETIC_TRAILS: PackedStringArray = [
	"default",
	"neon_plasma",
	"gold_bullion",
	"prismatic",
	"void_starlight",
]
const LEDGER_BUCKET_KEYS: PackedStringArray = [
	"bucket_rates",
	"scrap_bucket_rates",
	"production_buckets",
	"bucket_totals",
]
const EVOLUTION_ID_ELEMENTS: Dictionary = {
	"std_steel_ball": 0,
	"std_wrecking_ball": 0,
	"std_planet_crusher": 0,
	"fire_napalm": 1,
	"fire_wildfire": 1,
	"fire_solar_inferno": 1,
	"fire_explosive": 1,
	"fire_cluster_bomb": 1,
	"fire_supernova": 1,
	"frost_icicle": 2,
	"frost_glacial_spear": 2,
	"frost_absolute_zero": 2,
	"volt_chain": 3,
	"volt_tesla_storm": 3,
	"volt_thunder_god": 3,
	"poison_corrosive_acid": 4,
	"poison_plague": 4,
	"poison_biohazard": 4,
	"void_singularity": 5,
	"void_event_horizon": 5,
	"void_devourer": 5,
}
const VALID_BOSS_IDS: PackedStringArray = [
	"iron_cathedral",
	"walking_foundry",
	"frozen_leviathan",
	"clockwork_colossus",
	"worldbreaker",
]
const PRESTIGE_NODE_MAX_RANKS: Dictionary = {
	"pt_demo_craters": 5,
	"pt_demo_collapse": 5,
	"pt_demo_armor": 5,
	"pt_demo_crit": 3,
	"pt_auto_foreman": 1,
	"pt_auto_targeting": 5,
	"pt_auto_offline": 5,
	"pt_auto_refinery": 3,
	"pt_elem_charges": 5,
	"pt_elem_compound": 5,
	"pt_elem_evo_disc": 5,
	"pt_elem_infusion": 3,
}
const VALID_FOREMAN_PRIORITIES: PackedStringArray = [
	"balanced",
	"crew",
	"balls",
	"elemental",
	"expansion",
]
const VALID_FOREMAN_CREW: PackedStringArray = [
	"all",
	"batters",
	"cannons",
	"drones",
	"specialists",
]
const EQUIPMENT_ITEM_SLOTS: Dictionary = {
	"eq_bat_demo_order": "bat",
	"eq_bat_rebar_club": "bat",
	"eq_bat_splinter": "bat",
	"eq_bat_bell_ringer": "bat",
	"eq_gloves_thunderclap": "gloves",
	"eq_gloves_chalk_grip": "gloves",
	"eq_gloves_demo_derby": "gloves",
	"eq_helmet_foremans_crown": "helmet",
	"eq_helmet_hard_hat": "helmet",
	"eq_helmet_accountant": "helmet",
	"eq_boots_aftershock": "boots",
	"eq_boots_steel_toe": "boots",
	"eq_boots_wrecking_ball": "boots",
	"eq_pack_pocket_reactor": "backpack",
	"eq_pack_capacitor_satchel": "backpack",
	"eq_pack_showman": "backpack",
	"eq_pack_underdog": "backpack",
	"void_mantle": "backpack",
}
const VALID_EQUIPMENT_SLOTS: PackedStringArray = [
	"bat",
	"gloves",
	"helmet",
	"boots",
	"backpack",
]
const VALID_CHARACTER_IDS: PackedStringArray = [
	"slugger",
	"bulldozer",
	"ace",
	"alchemist",
]
const VALID_TRIAL_IDS: PackedStringArray = [
	"trial_lone_slugger",
	"trial_one_ball",
	"trial_zero_g",
	"trial_blitz_90",
	"trial_velocity_acoustics",
]
const VALID_SYNERGY_IDS: PackedStringArray = [
	"THERMAL_FRACTURE",
	"HYDRO_ARC",
	"SINGULARITY_DETONATION",
	"MOLTEN_TUNNELER",
	"CRYO_SHATTER",
	"CLUSTER_BARRAGE",
]


static func validate_and_sanitize_payload(raw_payload: Variant) -> Dictionary:
	var header: Dictionary = _validate_payload_structure(raw_payload)
	if header.is_empty():
		return {}

	var src: Dictionary = header["src"] as Dictionary
	var raw_econ: Dictionary = header["raw_econ"] as Dictionary
	var raw_schema: int = int(header["raw_schema"])

	var core: Dictionary = _sanitize_core_scalars(src, raw_econ, raw_schema)
	var ledger_res: Dictionary = _sanitize_ledger_section(
		src,
		raw_econ,
		raw_schema,
		int(core["highest_stage_cleared"]),
		int(core["total_ascensions"])
	)
	var clean_ledger: Dictionary = ledger_res["ledger"] as Dictionary
	var migrated_from_v1: bool = bool(ledger_res["migrated_from_v1"])
	var mirrors: Dictionary = _sync_ledger_mirrors(raw_econ, clean_ledger)

	var meta: Dictionary = _sanitize_meta_sections(src, raw_econ, clean_ledger, mirrors)
	var clean_econ: Dictionary = _build_clean_econ(core, clean_ledger, mirrors, meta)
	var clean_payload: Dictionary = _build_clean_payload(src, core, clean_ledger, meta, clean_econ)

	return {
		"payload": clean_payload,
		"migrated_from_v1": migrated_from_v1,
	}


static func _validate_payload_structure(raw_payload: Variant) -> Dictionary:
	if not (raw_payload is Dictionary):
		return {}
	var src: Dictionary = raw_payload as Dictionary
	if src.is_empty():
		return {}

	# Require valid schema version (1 or 2)
	var raw_schema: int = 1
	if src.has("schema"):
		var sv: Variant = src["schema"]
		if not (sv is int or sv is float):
			return {}
		if is_nan(float(sv)) or is_inf(float(sv)):
			return {}
		raw_schema = int(sv)
		if raw_schema < 1 or raw_schema > SAVE_SCHEMA_VERSION:
			return {}

	# Require valid "economy" Dictionary section with recognizable save structure
	if not src.has("economy") or not (src["economy"] is Dictionary):
		return {}
	var raw_econ: Dictionary = src["economy"] as Dictionary
	if raw_econ.is_empty():
		return {}
	var has_econ_marker: bool = (
		raw_econ.has("ledger")
		or raw_econ.has("scrap")
		or raw_econ.has("lifetime_scrap")
		or raw_econ.has("levels")
		or raw_econ.has("version")
	)
	if not has_econ_marker:
		return {}

	# Reject wrong structural types on nested core sections
	if raw_econ.has("levels") and not (raw_econ["levels"] is Dictionary):
		return {}
	if raw_econ.has("ledger") and raw_econ["ledger"] != null and not (raw_econ["ledger"] is Dictionary):
		return {}
	if src.has("ledger") and src["ledger"] != null and not (src["ledger"] is Dictionary):
		return {}

	return {
		"src": src,
		"raw_econ": raw_econ,
		"raw_schema": raw_schema,
	}


static func _sanitize_core_scalars(src: Dictionary, raw_econ: Dictionary, raw_schema: int) -> Dictionary:
	var stage_number: int = sanitize_int(src.get("stage_number", 1), 1, 1000000, 1)
	var default_cleared: int = maxi(0, stage_number - 1) if raw_schema == 1 else 0
	return {
		"stage_number": stage_number,
		"material_tier": sanitize_int(src.get("material_tier", 1), 1, 1000000, 1),
		"high_score": sanitize_int(src.get("high_score", 0), 0, 9007199254740991, 0),
		"saved_unix": sanitize_non_neg_float(src.get("saved_unix", 0.0), 0.0, MAX_UNIX_TIMESTAMP),
		"total_ascensions": sanitize_int(raw_econ.get("total_ascensions", 0), 0, 1000000, 0),
		"highest_stage_cleared": sanitize_int(
			raw_econ.get("highest_stage_cleared", src.get("highest_stage_cleared", default_cleared)),
			0, 1000000, default_cleared
		),
		"highest_post_asc_stage": sanitize_int(
			raw_econ.get("highest_post_asc_stage", src.get("highest_post_asc_stage", 0)),
			0, 1000000, 0
		),
		"total_refinery_transmutes": sanitize_int(raw_econ.get("total_refinery_transmutes", 0), 0, 1000000000, 0),
		"plot_tier_unlocked": sanitize_int(raw_econ.get("plot_tier_unlocked", 0), 0, 3, 0),
		"farm_current_tier": bool(raw_econ.get("farm_current_tier", false)),
		"auto_advance_enabled": bool(raw_econ.get("auto_advance_enabled", true)),
		"contracts_enabled": bool(raw_econ.get("contracts_enabled", true)),
		"hide_contract_offers": bool(raw_econ.get("hide_contract_offers", false)),
	}


static func _sanitize_ledger_section(
	src: Dictionary,
	raw_econ: Dictionary,
	raw_schema: int,
	highest_stage_cleared: int,
	total_ascensions: int
) -> Dictionary:
	var raw_ledger: Dictionary = {}
	if raw_econ.has("ledger") and raw_econ["ledger"] is Dictionary and not (raw_econ["ledger"] as Dictionary).is_empty():
		raw_ledger = raw_econ["ledger"] as Dictionary
	elif src.has("ledger") and src["ledger"] is Dictionary and not (src["ledger"] as Dictionary).is_empty():
		raw_ledger = src["ledger"] as Dictionary

	var migrated_from_v1: bool = (raw_schema == 1) or raw_ledger.is_empty()
	var clean_ledger: Dictionary = {}

	if not raw_ledger.is_empty():
		for cur_id: String in CURRENCY_IDS:
			var is_int_cur: bool = INTEGER_CURRENCIES.has(cur_id)
			var raw_acct_v: Variant = raw_ledger.get(cur_id, {})
			var raw_acct: Dictionary = (raw_acct_v as Dictionary) if raw_acct_v is Dictionary else {}
			clean_ledger[cur_id] = _sanitize_ledger_account(cur_id, raw_acct, is_int_cur)
		if raw_ledger.has("best_scrap_per_sec"):
			clean_ledger["best_scrap_per_sec"] = sanitize_non_neg_float(raw_ledger["best_scrap_per_sec"], 0.0)
		for bk: String in LEDGER_BUCKET_KEYS:
			if raw_ledger.has(bk) and raw_ledger[bk] is Dictionary:
				clean_ledger[bk] = _sanitize_float_map(raw_ledger[bk] as Dictionary)
	else:
		clean_ledger = _migrate_v1_ledger(raw_econ, highest_stage_cleared, total_ascensions)

	return {
		"ledger": clean_ledger,
		"migrated_from_v1": migrated_from_v1,
	}


static func _migrate_v1_ledger(
	raw_econ: Dictionary,
	highest_stage_cleared: int,
	total_ascensions: int
) -> Dictionary:
	var v1_scrap: float = sanitize_non_neg_float(raw_econ.get("scrap", 0.0), 0.0)
	var v1_run_scrap: float = sanitize_non_neg_float(raw_econ.get("run_scrap", v1_scrap), 0.0)
	var v1_life_scrap: float = maxf(v1_scrap, sanitize_non_neg_float(raw_econ.get("lifetime_scrap", v1_scrap), 0.0))
	var v1_ema: float = sanitize_non_neg_float(raw_econ.get("ema_scrap_per_sec", 0.0), 0.0)
	var v1_shards: int = sanitize_int(raw_econ.get("core_shards", 0), 0, 1000000000, 0)
	var v1_permits: int = sanitize_int(raw_econ.get("demolition_permits", 0), 0, 1000000000, 0)
	var v1_total_permits: int = maxi(
		v1_permits,
		sanitize_int(raw_econ.get("total_permits_earned", v1_permits), 0, 1000000000, v1_permits)
	)

	var shards_unlocked: bool = (v1_shards > 0 or highest_stage_cleared >= 1)
	var permits_unlocked: bool = (v1_permits > 0 or total_ascensions > 0)
	return {
		"scrap": {
			"current": v1_scrap, "run_earned": v1_run_scrap, "lifetime_earned": v1_life_scrap,
			"peak_balance": v1_life_scrap, "unlocked": true, "discovered": true,
			"ema_rate": v1_ema, "peak_rate": v1_ema, "source_breakdown": {},
		},
		"shards": {
			"current": float(v1_shards), "run_earned": float(v1_shards), "lifetime_earned": float(v1_shards),
			"peak_balance": float(v1_shards), "unlocked": shards_unlocked, "discovered": shards_unlocked,
			"ema_rate": 0.0, "peak_rate": 0.0, "source_breakdown": {},
		},
		"essence": {
			"current": 0.0, "run_earned": 0.0, "lifetime_earned": 0.0, "peak_balance": 0.0,
			"unlocked": (highest_stage_cleared >= 2), "discovered": (highest_stage_cleared >= 1),
			"ema_rate": 0.0, "peak_rate": 0.0, "source_breakdown": {},
		},
		"permits": {
			"current": float(v1_permits), "run_earned": 0.0, "lifetime_earned": float(v1_total_permits),
			"peak_balance": float(v1_total_permits), "unlocked": permits_unlocked,
			"discovered": (permits_unlocked or v1_life_scrap >= 10000000.0),
			"ema_rate": 0.0, "peak_rate": 0.0, "source_breakdown": {},
		},
		"relics": {
			"current": 0.0, "run_earned": 0.0, "lifetime_earned": 0.0, "peak_balance": 0.0,
			"unlocked": false, "discovered": (total_ascensions >= 1),
			"ema_rate": 0.0, "peak_rate": 0.0, "source_breakdown": {},
		},
	}


static func _sync_ledger_mirrors(raw_econ: Dictionary, clean_ledger: Dictionary) -> Dictionary:
	var scrap_acct: Dictionary = clean_ledger["scrap"] as Dictionary
	var shards_acct: Dictionary = clean_ledger["shards"] as Dictionary
	var permits_acct: Dictionary = clean_ledger["permits"] as Dictionary

	var clean_scrap: float = float(scrap_acct["current"])
	var clean_run_scrap: float = float(scrap_acct["run_earned"])
	var clean_life_scrap: float = maxf(
		float(scrap_acct["lifetime_earned"]),
		sanitize_non_neg_float(raw_econ.get("lifetime_scrap", 0.0), 0.0)
	)
	scrap_acct["lifetime_earned"] = clean_life_scrap
	scrap_acct["peak_balance"] = maxf(float(scrap_acct["peak_balance"]), clean_scrap)

	var clean_permits: int = int(permits_acct["current"])
	var clean_total_permits: int = maxi(
		clean_permits,
		sanitize_int(raw_econ.get("total_permits_earned", clean_permits), 0, 1000000000, clean_permits)
	)
	permits_acct["lifetime_earned"] = maxf(float(permits_acct["lifetime_earned"]), float(clean_total_permits))

	return {
		"scrap": clean_scrap,
		"run_scrap": clean_run_scrap,
		"lifetime_scrap": clean_life_scrap,
		"ema_scrap_per_sec": float(scrap_acct["ema_rate"]),
		"core_shards": int(shards_acct["current"]),
		"demolition_permits": clean_permits,
		"total_permits_earned": clean_total_permits,
		"scrap_peak_rate": float(scrap_acct.get("peak_rate", 0.0)),
	}


static func _sanitize_meta_sections(
	src: Dictionary,
	raw_econ: Dictionary,
	clean_ledger: Dictionary,
	mirrors: Dictionary
) -> Dictionary:
	var best_sps: float = maxf(
		float(mirrors["scrap_peak_rate"]),
		maxf(
			sanitize_non_neg_float(raw_econ.get("best_scrap_per_sec", src.get("best_scrap_per_sec", 0.0)), 0.0),
			sanitize_non_neg_float(clean_ledger.get("best_scrap_per_sec", 0.0), 0.0)
		)
	)
	clean_ledger["best_scrap_per_sec"] = best_sps

	var trail_id: String = _sanitize_cosmetic_trail_id(
		raw_econ.get("cosmetic_trail_id", src.get("cosmetic_trail_id", "default"))
	)
	var evo_unlocked: Array[String] = _sanitize_evolutions_unlocked(
		raw_econ.get("evolutions_unlocked", src.get("evolutions_unlocked", []))
	)
	var eq_owned: Array[String] = _sanitize_equipment_owned(
		raw_econ.get("equipment_owned", src.get("equipment_owned", []))
	)
	var chars_unlocked: Array[String] = _sanitize_characters_unlocked(
		raw_econ.get("characters_unlocked", src.get("characters_unlocked", []))
	)
	var active_char: String = _sanitize_active_character_id(
		raw_econ.get("active_character_id", src.get("active_character_id", "slugger")),
		chars_unlocked
	)

	return {
		"first_clear_stages": _sanitize_stage_flag_dict(raw_econ.get("first_clear_stages", src.get("first_clear_stages", {}))),
		"first_post_asc_stages": _sanitize_stage_flag_dict(raw_econ.get("first_post_asc_stages", {})),
		"refinery_counts": _sanitize_count_dict(raw_econ.get("refinery_counts", src.get("refinery_counts", {})), 1000000000),
		"levels": _sanitize_levels_dict(raw_econ.get("levels", {})),
		"stage_records": _sanitize_stage_records(raw_econ.get("stage_records", src.get("stage_records", {}))),
		"avg_clear_sec": sanitize_non_neg_float(raw_econ.get("avg_clear_sec", src.get("avg_clear_sec", 0.0)), 0.0, MAX_CLEAR_SEC),
		"total_clears_timed": sanitize_int(raw_econ.get("total_clears_timed", src.get("total_clears_timed", 0)), 0, 1000000000, 0),
		"best_scrap_per_sec": best_sps,
		"cosmetic_trail_id": trail_id,
		"unlocked_trails": _sanitize_unlocked_trails(raw_econ.get("unlocked_trails", src.get("unlocked_trails", [])), trail_id),
		"settings": _sanitize_m4_settings(src.get("settings", raw_econ.get("settings", {}))),
		"evolutions_unlocked": evo_unlocked,
		"active_evolutions": _sanitize_active_evolutions(raw_econ.get("active_evolutions", src.get("active_evolutions", {})), evo_unlocked),
		"bosses_defeated": _sanitize_bosses_defeated(raw_econ.get("bosses_defeated", src.get("bosses_defeated", []))),
		"boss_records": _sanitize_boss_records(raw_econ.get("boss_records", src.get("boss_records", {}))),
		"prestige_ranks": _sanitize_prestige_ranks(raw_econ.get("prestige_ranks", src.get("prestige_ranks", {}))),
		"foreman_config": _sanitize_foreman_config(raw_econ.get("foreman_config", src.get("foreman_config", {}))),
		"equipment_owned": eq_owned,
		"equipped_gear": _sanitize_equipped_gear(raw_econ.get("equipped_gear", src.get("equipped_gear", {})), eq_owned),
		"collection": _sanitize_collection_dict(raw_econ.get("collection", src.get("collection", {}))),
		"characters_unlocked": chars_unlocked,
		"active_character_id": active_char,
		"trials_completed": _sanitize_trials_completed(raw_econ.get("trials_completed", src.get("trials_completed", []))),
		"pinned_upgrades": _sanitize_pinned_upgrades(raw_econ.get("pinned_upgrades", src.get("pinned_upgrades", []))),
		"build_presets": _sanitize_build_presets(raw_econ.get("build_presets", src.get("build_presets", []))),
		"crew_roster": _sanitize_crew_roster(raw_econ.get("crew_roster", src.get("crew_roster", {}))),
		"ascension_history": _sanitize_ascension_history(raw_econ.get("ascension_history", src.get("ascension_history", []))),
		"training_grounds": TrainingMasteryScript.sanitize_dict(raw_econ.get("training_grounds", src.get("training_grounds", {}))),
	}


static func _build_clean_econ(
	core: Dictionary,
	clean_ledger: Dictionary,
	mirrors: Dictionary,
	meta: Dictionary
) -> Dictionary:
	return {
		"version": 3,
		"ledger": clean_ledger,
		"scrap": mirrors["scrap"],
		"lifetime_scrap": mirrors["lifetime_scrap"],
		"run_scrap": mirrors["run_scrap"],
		"core_shards": mirrors["core_shards"],
		"demolition_permits": mirrors["demolition_permits"],
		"total_permits_earned": mirrors["total_permits_earned"],
		"total_ascensions": core["total_ascensions"],
		"highest_stage_cleared": core["highest_stage_cleared"],
		"highest_post_asc_stage": core["highest_post_asc_stage"],
		"first_clear_stages": meta["first_clear_stages"],
		"first_post_asc_stages": meta["first_post_asc_stages"],
		"refinery_counts": meta["refinery_counts"],
		"total_refinery_transmutes": core["total_refinery_transmutes"],
		"plot_tier_unlocked": core["plot_tier_unlocked"],
		"farm_current_tier": core["farm_current_tier"],
		"auto_advance_enabled": core["auto_advance_enabled"],
		"contracts_enabled": core["contracts_enabled"],
		"hide_contract_offers": core["hide_contract_offers"],
		"ema_scrap_per_sec": mirrors["ema_scrap_per_sec"],
		"stage_records": meta["stage_records"],
		"avg_clear_sec": meta["avg_clear_sec"],
		"total_clears_timed": meta["total_clears_timed"],
		"best_scrap_per_sec": meta["best_scrap_per_sec"],
		"cosmetic_trail_id": meta["cosmetic_trail_id"],
		"unlocked_trails": meta["unlocked_trails"],
		"evolutions_unlocked": meta["evolutions_unlocked"],
		"active_evolutions": meta["active_evolutions"],
		"bosses_defeated": meta["bosses_defeated"],
		"boss_records": meta["boss_records"],
		"prestige_ranks": meta["prestige_ranks"],
		"foreman_config": meta["foreman_config"],
		"equipment_owned": meta["equipment_owned"],
		"equipped_gear": meta["equipped_gear"],
		"collection": meta["collection"],
		"characters_unlocked": meta["characters_unlocked"],
		"active_character_id": meta["active_character_id"],
		"trials_completed": meta["trials_completed"],
		"pinned_upgrades": meta["pinned_upgrades"],
		"build_presets": meta["build_presets"],
		"crew_roster": meta["crew_roster"],
		"ascension_history": meta["ascension_history"],
		"training_grounds": meta["training_grounds"],
		"levels": meta["levels"],
	}


static func _build_clean_payload(
	src: Dictionary,
	core: Dictionary,
	clean_ledger: Dictionary,
	meta: Dictionary,
	clean_econ: Dictionary
) -> Dictionary:
	var out: Dictionary = {
		"schema": SAVE_SCHEMA_VERSION,
		"saved_unix": core["saved_unix"],
		"stage_number": core["stage_number"],
		"material_tier": core["material_tier"],
		"high_score": core["high_score"],
		"highest_stage_cleared": core["highest_stage_cleared"],
		"highest_post_asc_stage": core["highest_post_asc_stage"],
		"first_clear_stages": (meta["first_clear_stages"] as Dictionary).duplicate(true),
		"refinery_counts": (meta["refinery_counts"] as Dictionary).duplicate(true),
		"ledger": clean_ledger.duplicate(true),
		"stage_records": (meta["stage_records"] as Dictionary).duplicate(true),
		"avg_clear_sec": meta["avg_clear_sec"],
		"total_clears_timed": meta["total_clears_timed"],
		"best_scrap_per_sec": meta["best_scrap_per_sec"],
		"cosmetic_trail_id": meta["cosmetic_trail_id"],
		"unlocked_trails": (meta["unlocked_trails"] as Array[String]).duplicate(),
		"evolutions_unlocked": (meta["evolutions_unlocked"] as Array[String]).duplicate(),
		"active_evolutions": (meta["active_evolutions"] as Dictionary).duplicate(true),
		"bosses_defeated": (meta["bosses_defeated"] as Array[String]).duplicate(),
		"boss_records": (meta["boss_records"] as Dictionary).duplicate(true),
		"prestige_ranks": (meta["prestige_ranks"] as Dictionary).duplicate(true),
		"foreman_config": (meta["foreman_config"] as Dictionary).duplicate(true),
		"equipment_owned": (meta["equipment_owned"] as Array[String]).duplicate(),
		"equipped_gear": (meta["equipped_gear"] as Dictionary).duplicate(true),
		"collection": (meta["collection"] as Dictionary).duplicate(true),
		"characters_unlocked": (meta["characters_unlocked"] as Array[String]).duplicate(),
		"active_character_id": meta["active_character_id"],
		"trials_completed": (meta["trials_completed"] as Array[String]).duplicate(),
		"pinned_upgrades": (meta["pinned_upgrades"] as Array[String]).duplicate(),
		"build_presets": (meta["build_presets"] as Array).duplicate(true),
		"settings": meta["settings"],
		"economy": clean_econ,
	}
	if src.has("contracts") and src["contracts"] is Dictionary:
		out["contracts"] = _sanitize_contracts_dict(src["contracts"] as Dictionary)
	if src.has("daily_records") and src["daily_records"] is Dictionary:
		out["daily_records"] = _sanitize_daily_records(src["daily_records"] as Dictionary)
	return out


static func _sanitize_levels_dict(raw_levels_v: Variant) -> Dictionary:
	var clean_levels: Dictionary = {}
	if not (raw_levels_v is Dictionary):
		return clean_levels
	for k: Variant in (raw_levels_v as Dictionary).keys():
		var ks: String = str(k).strip_edges()
		if ks.is_empty():
			continue
		var entry: Dictionary = EconomyCatalogScript.get_entry(ks)
		var max_lv: int = int(entry.get("max_level", 0)) if not entry.is_empty() else 0
		var cap: int = max_lv if max_lv > 0 else MAX_UPGRADE_LEVEL_FALLBACK
		var lv: int = sanitize_int((raw_levels_v as Dictionary)[k], 0, cap, 0)
		if lv > 0:
			clean_levels[ks] = lv
	return clean_levels


static func _sanitize_daily_records(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var count: int = 0
	for k: Variant in raw.keys():
		if count >= 64:
			break
		var ks: String = str(k).strip_edges().left(32)
		if ks.is_empty():
			continue
		var v: Variant = raw[k]
		if not (v is Dictionary):
			continue
		var d: Dictionary = v as Dictionary
		var sc: int = sanitize_int(d.get("score", 0), 0, 2000000000, 0)
		var ms: int = sanitize_int(d.get("clear_ms", 0), 0, 86400000, 0)
		if sc > 0:
			out[ks] = {"score": sc, "clear_ms": ms}
			count += 1
	return out


static func _sanitize_stage_records(val: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (val is Dictionary):
		return out
	for k: Variant in (val as Dictionary).keys():
		if out.size() >= MAX_STAGE_RECORDS:
			break
		var st: int = sanitize_int(k, 0, 1000000, -1)
		if st < 0:
			continue
		var entry_v: Variant = (val as Dictionary)[k]
		if entry_v is Dictionary:
			var ed: Dictionary = entry_v as Dictionary
			var best_s: float = sanitize_non_neg_float(ed.get("best_sec", 0.0), 0.0, MAX_CLEAR_SEC)
			var last_s: float = sanitize_non_neg_float(ed.get("last_sec", best_s), 0.0, MAX_CLEAR_SEC)
			var clears: int = sanitize_int(ed.get("clears", 1 if best_s > 0.0 else 0), 0, 1000000000, 0)
			if best_s > 0.0 or clears > 0:
				out[str(st)] = {"best_sec": best_s, "last_sec": last_s, "clears": clears}
		else:
			var sec: float = sanitize_non_neg_float(entry_v, 0.0, MAX_CLEAR_SEC)
			if sec > 0.0:
				out[str(st)] = sec
	return out


static func _sanitize_cosmetic_trail_id(val: Variant) -> String:
	if val == null:
		return "default"
	var tid: String = str(val).strip_edges().to_lower()
	return tid if VALID_COSMETIC_TRAILS.has(tid) else "default"


static func _sanitize_unlocked_trails(val: Variant, active_trail: String) -> Array[String]:
	var out: Array[String] = ["default"]
	var seen: Dictionary = {"default": true}
	if val is Array:
		for item: Variant in (val as Array):
			var tid: String = str(item).strip_edges().to_lower()
			if VALID_COSMETIC_TRAILS.has(tid) and not seen.has(tid):
				seen[tid] = true
				out.append(tid)
	elif val is Dictionary:
		for k: Variant in (val as Dictionary).keys():
			if not bool((val as Dictionary)[k]):
				continue
			var tid: String = str(k).strip_edges().to_lower()
			if VALID_COSMETIC_TRAILS.has(tid) and not seen.has(tid):
				seen[tid] = true
				out.append(tid)
	if VALID_COSMETIC_TRAILS.has(active_trail) and not seen.has(active_trail):
		out.append(active_trail)
	return out


static func _sanitize_evolutions_unlocked(val: Variant) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	if val is Array:
		for item: Variant in (val as Array):
			if item == null:
				continue
			var eid: String = str(item).strip_edges().to_lower()
			if EVOLUTION_ID_ELEMENTS.has(eid) and not seen.has(eid):
				seen[eid] = true
				out.append(eid)
	elif val is Dictionary:
		for k: Variant in (val as Dictionary).keys():
			if not bool((val as Dictionary)[k]):
				continue
			var eid: String = str(k).strip_edges().to_lower()
			if EVOLUTION_ID_ELEMENTS.has(eid) and not seen.has(eid):
				seen[eid] = true
				out.append(eid)
	return out


static func _sanitize_active_evolutions(val: Variant, unlocked: Array[String]) -> Dictionary:
	var out: Dictionary = {}
	if not (val is Dictionary):
		return out
	var unlocked_set: Dictionary = {}
	for eid: String in unlocked:
		unlocked_set[eid] = true
	for k: Variant in (val as Dictionary).keys():
		var elem_id: int = sanitize_int(k, 0, 5, -1)
		if elem_id < 0 or elem_id > 5:
			continue
		var raw_id: Variant = (val as Dictionary)[k]
		if raw_id == null:
			continue
		var eid: String = str(raw_id).strip_edges().to_lower()
		if not EVOLUTION_ID_ELEMENTS.has(eid) or int(EVOLUTION_ID_ELEMENTS[eid]) != elem_id:
			continue
		if not unlocked_set.has(eid):
			continue
		out[str(elem_id)] = eid
	return out


static func _sanitize_bosses_defeated(val: Variant) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	if val is Array:
		for item: Variant in (val as Array):
			if item == null:
				continue
			var bid: String = str(item).strip_edges().to_lower()
			if VALID_BOSS_IDS.has(bid) and not seen.has(bid):
				seen[bid] = true
				out.append(bid)
	elif val is Dictionary:
		for k: Variant in (val as Dictionary).keys():
			if not bool((val as Dictionary)[k]):
				continue
			var bid: String = str(k).strip_edges().to_lower()
			if VALID_BOSS_IDS.has(bid) and not seen.has(bid):
				seen[bid] = true
				out.append(bid)
	return out


static func _sanitize_boss_records(val: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (val is Dictionary):
		return out
	for k: Variant in (val as Dictionary).keys():
		if k == null:
			continue
		var bid: String = str(k).strip_edges().to_lower()
		if not VALID_BOSS_IDS.has(bid):
			continue
		var entry_v: Variant = (val as Dictionary)[k]
		if not (entry_v is Dictionary):
			continue
		var ed: Dictionary = entry_v as Dictionary
		var best_s: float = sanitize_non_neg_float(ed.get("best_sec", 0.0), 0.0, MAX_CLEAR_SEC)
		var defs: int = sanitize_int(ed.get("defeats", 0), 0, 1000000000, 0)
		if best_s > 0.0 or defs > 0:
			out[bid] = {"best_sec": best_s, "defeats": defs}
	return out


static func _sanitize_prestige_ranks(val: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (val is Dictionary):
		return out
	for k: Variant in (val as Dictionary).keys():
		if k == null:
			continue
		var nid: String = str(k).strip_edges().to_lower()
		if not PRESTIGE_NODE_MAX_RANKS.has(nid):
			continue
		var max_rk: int = int(PRESTIGE_NODE_MAX_RANKS[nid])
		var rk: int = sanitize_int((val as Dictionary)[k], 0, max_rk, 0)
		if rk > 0:
			out[nid] = rk
	return out


static func _sanitize_foreman_config(val: Variant) -> Dictionary:
	var src: Dictionary = (val as Dictionary) if val is Dictionary else {}
	var prio: String = str(src.get("priority", "balanced")).strip_edges().to_lower()
	if not VALID_FOREMAN_PRIORITIES.has(prio):
		prio = "balanced"
	var crew: String = str(src.get("preferred_crew", "all")).strip_edges().to_lower()
	if not VALID_FOREMAN_CREW.has(crew):
		crew = "all"

	var reserve: float = _sanitize_clamped_float(src.get("min_reserve_pct", 0.20), 0.0, 0.80, 0.20)
	var thresh: float = _sanitize_clamped_float(src.get("refinery_scrap_threshold", 500000.0), 1000.0, MAX_CURRENCY_VALUE, 500000.0)
	return {
		"enabled": bool(src.get("enabled", false)),
		"priority": prio,
		"min_reserve_pct": reserve,
		"buy_milestones_only": bool(src.get("buy_milestones_only", false)),
		"preferred_crew": crew,
		"auto_stage_advance": bool(src.get("auto_stage_advance", true)),
		"auto_refinery_enabled": bool(src.get("auto_refinery_enabled", false)),
		"refinery_scrap_threshold": thresh,
		"purchase_queue": _sanitize_queue_list(src.get("purchase_queue", [])),
	}


static func _is_valid_queue_id(uid: String) -> bool:
	if uid.is_empty():
		return false
	var entry: Dictionary = EconomyCatalogScript.get_entry(uid)
	return not entry.is_empty() and not bool(entry.get("is_refinery", false)) and str(entry.get("tab", "")) != "ASCEND"


static func _sanitize_queue_list(raw_q: Variant) -> Array[String]:
	var out: Array[String] = []
	if not (raw_q is Array):
		return out
	for item: Variant in (raw_q as Array):
		if out.size() >= 8 or item == null:
			break
		var uid: String = str(item).strip_edges()
		if _is_valid_queue_id(uid):
			out.append(uid)
	return out


static func _sanitize_pinned_upgrades(val: Variant) -> Array[String]:
	var out: Array[String] = []
	if not (val is Array):
		return out
	for item: Variant in (val as Array):
		if out.size() >= 2 or item == null:
			break
		var uid: String = str(item).strip_edges()
		if _is_valid_queue_id(uid) and not out.has(uid):
			out.append(uid)
	return out


static func _sanitize_build_presets(val: Variant) -> Array:
	var out: Array = []
	if not (val is Array):
		return out
	for item: Variant in (val as Array):
		if out.size() >= 3:
			break
		if not (item is Dictionary) or (item as Dictionary).is_empty():
			out.append({})
			continue
		var p: Dictionary = item as Dictionary
		var cid: String = str(p.get("character_id", "slugger")).strip_edges().to_lower()
		if not VALID_CHARACTER_IDS.has(cid):
			cid = "slugger"
		var prio: String = str(p.get("foreman_priority", "balanced")).strip_edges().to_lower()
		if not VALID_FOREMAN_PRIORITIES.has(prio):
			prio = "balanced"
		var gear_clean: Dictionary = {}
		if p.get("equipped_gear") is Dictionary:
			for gk: Variant in (p["equipped_gear"] as Dictionary).keys():
				var sk: String = str(gk).strip_edges().to_lower()
				var iid: String = str((p["equipped_gear"] as Dictionary)[gk]).strip_edges().to_lower()
				if VALID_EQUIPMENT_SLOTS.has(sk) and EQUIPMENT_ITEM_SLOTS.has(iid) and str(EQUIPMENT_ITEM_SLOTS[iid]) == sk:
					gear_clean[sk] = iid
		var evo_clean: Dictionary = {}
		if p.get("active_evolutions") is Dictionary:
			for ek: Variant in (p["active_evolutions"] as Dictionary).keys():
				var eid: String = str((p["active_evolutions"] as Dictionary)[ek]).strip_edges().to_lower()
				if EVOLUTION_ID_ELEMENTS.has(eid):
					evo_clean[str(int(EVOLUTION_ID_ELEMENTS[eid]))] = eid
		out.append({
			"label": str(p.get("label", "Preset %d" % (out.size() + 1))).strip_edges().left(24),
			"character_id": cid,
			"equipped_gear": gear_clean,
			"active_evolutions": evo_clean,
			"foreman_priority": prio,
			"foreman_reserve_pct": _sanitize_clamped_float(p.get("foreman_reserve_pct", 0.20), 0.0, 0.80, 0.20),
			"foreman_queue": _sanitize_queue_list(p.get("foreman_queue", [])),
		})
	return out


static func _sanitize_equipment_owned(val: Variant) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	if val is Array:
		for item: Variant in (val as Array):
			if item == null:
				continue
			var iid: String = str(item).strip_edges().to_lower()
			if EQUIPMENT_ITEM_SLOTS.has(iid) and not seen.has(iid):
				seen[iid] = true
				out.append(iid)
	elif val is Dictionary:
		for k: Variant in (val as Dictionary).keys():
			if not bool((val as Dictionary)[k]):
				continue
			var iid: String = str(k).strip_edges().to_lower()
			if EQUIPMENT_ITEM_SLOTS.has(iid) and not seen.has(iid):
				seen[iid] = true
				out.append(iid)
	return out


static func _sanitize_equipped_gear(val: Variant, owned: Array[String]) -> Dictionary:
	var out: Dictionary = {}
	if not (val is Dictionary):
		return out
	var owned_set: Dictionary = {}
	for iid: String in owned:
		owned_set[iid] = true
	for k: Variant in (val as Dictionary).keys():
		if k == null:
			continue
		var slot: String = str(k).strip_edges().to_lower()
		if not VALID_EQUIPMENT_SLOTS.has(slot):
			continue
		var raw_item: Variant = (val as Dictionary)[k]
		if raw_item == null:
			continue
		var iid: String = str(raw_item).strip_edges().to_lower()
		if not EQUIPMENT_ITEM_SLOTS.has(iid) or str(EQUIPMENT_ITEM_SLOTS[iid]) != slot:
			continue
		if not owned_set.has(iid):
			continue
		out[slot] = iid
	return out


static func _sanitize_collection_dict(val: Variant) -> Dictionary:
	var src: Dictionary = (val as Dictionary) if val is Dictionary else {}
	var clean_syn_counts: Dictionary = _sanitize_synergy_counts(src.get("synergy_counts", {}))
	var clean_syn_list: Array[String] = _sanitize_synergy_list(src.get("synergies_discovered", []), clean_syn_counts)
	return {
		"reactions_discovered": _sanitize_reactions_list(src.get("reactions_discovered", [])),
		"materials_discovered": _sanitize_materials_list(src.get("materials_discovered", [])),
		"synergies_discovered": clean_syn_list,
		"synergy_counts": clean_syn_counts,
		"lifetime_voxels_destroyed": sanitize_int(src.get("lifetime_voxels_destroyed", 0), 0, 9007199254740991, 0),
		"largest_collapse_voxels": sanitize_int(src.get("largest_collapse_voxels", 0), 0, 1000000000, 0),
		"highest_combo": sanitize_int(src.get("highest_combo", 0), 0, 1000000000, 0),
	}


static func _sanitize_synergy_counts(raw_c: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (raw_c is Dictionary):
		return out
	for k: Variant in (raw_c as Dictionary).keys():
		if k == null:
			continue
		var sk: String = str(k).strip_edges().to_upper()
		if not VALID_SYNERGY_IDS.has(sk):
			continue
		var cnt: int = sanitize_int((raw_c as Dictionary)[k], 0, 9999999, 0)
		if cnt > 0:
			out[sk] = cnt
	return out


static func _sanitize_synergy_list(raw_s: Variant, counts: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	if raw_s is Array:
		for item: Variant in (raw_s as Array):
			if item == null:
				continue
			var sk: String = str(item).strip_edges().to_upper()
			if VALID_SYNERGY_IDS.has(sk) and not seen.has(sk):
				seen[sk] = true
				out.append(sk)
	for k: Variant in counts.keys():
		var sk: String = str(k)
		if VALID_SYNERGY_IDS.has(sk) and not seen.has(sk):
			seen[sk] = true
			out.append(sk)
	return out


static func _sanitize_reactions_list(raw_r: Variant) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	if raw_r is Array:
		for item: Variant in (raw_r as Array):
			if out.size() >= 64 or item == null:
				continue
			var rs: String = str(item).strip_edges().left(64)
			if not rs.is_empty() and not seen.has(rs):
				seen[rs] = true
				out.append(rs)
	elif raw_r is Dictionary:
		for k: Variant in (raw_r as Dictionary).keys():
			if out.size() >= 64 or not bool((raw_r as Dictionary)[k]):
				continue
			var rs: String = str(k).strip_edges().left(64)
			if not rs.is_empty() and not seen.has(rs):
				seen[rs] = true
				out.append(rs)
	return out


static func _sanitize_materials_list(raw_m: Variant) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	if not (raw_m is Array):
		return out
	for item: Variant in (raw_m as Array):
		if out.size() >= 64 or item == null:
			continue
		if item is int or item is float:
			var mf: float = float(item)
			if is_nan(mf) or is_inf(mf) or mf < 0.0 or mf > 255.0:
				continue
			var mi: int = int(floor(mf))
			var mk: String = "i:%d" % mi
			if not seen.has(mk):
				seen[mk] = true
				out.append(mi)
		elif item is String:
			var ms: String = (item as String).strip_edges().left(64)
			var mlow: String = ms.to_lower()
			if ms.is_empty() or mlow == "nan" or mlow == "inf" or mlow == "-inf":
				continue
			if ms.is_valid_int():
				var msi: int = ms.to_int()
				if msi < 0 or msi > 255:
					continue
				var mk2: String = "i:%d" % msi
				if not seen.has(mk2):
					seen[mk2] = true
					out.append(msi)
			else:
				var mk3: String = "s:%s" % ms
				if not seen.has(mk3):
					seen[mk3] = true
					out.append(ms)
	return out


static func _sanitize_m4_settings(val: Variant) -> Dictionary:
	var src: Dictionary = (val as Dictionary) if val is Dictionary else {}
	var density_raw: Variant = src.get("damage_number_density", 1)
	var density: int = 1
	if density_raw is String:
		var ds: String = (density_raw as String).strip_edges().to_lower()
		if ds == "off" or ds == "none" or ds == "minimal":
			density = 0
		elif ds == "normal" or ds == "low" or ds == "reduced":
			density = 1
		elif ds == "full" or ds == "high":
			density = 2
		else:
			density = sanitize_int(ds, 0, 2, 1)
	else:
		density = sanitize_int(density_raw, 0, 2, 1)

	var shake: float = _sanitize_clamped_float(src.get("camera_shake_scale", 1.0), 0.0, 1.0, 1.0)
	return {
		"damage_number_density": density,
		"camera_shake_scale": shake,
		"colorblind_mode": bool(src.get("colorblind_mode", false)),
		"cinematics_enabled": bool(src.get("cinematics_enabled", true)),
	}


static func _sanitize_float_map(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in d.keys():
		var ks: String = str(k).strip_edges().left(64)
		if ks.is_empty():
			continue
		out[ks] = sanitize_non_neg_float(d[k], 0.0)
	return out


static func _sanitize_contracts_dict(raw_c: Dictionary) -> Dictionary:
	# Mirrors ContractState.serialize() lossless schema while sanitizing all fields.
	# Unfinished active objectives are never persisted and are cancelled on reload by ContractState.deserialize().
	var out: Dictionary = {
		"contracts_enabled": bool(raw_c.get("contracts_enabled", true)),
		"hide_contract_offers": bool(raw_c.get("hide_contract_offers", false)),
		"attempt_seq": sanitize_int(raw_c.get("attempt_seq", 0), 0, 1000000000, 0),
		"turret_contract_ever_offered": bool(raw_c.get("turret_contract_ever_offered", false)),
		"lifetime_completed": sanitize_int(raw_c.get("lifetime_completed", 0), 0, 1000000000, 0),
		"lifetime_bonus_scrap": sanitize_non_neg_float(raw_c.get("lifetime_bonus_scrap", 0.0), 0.0),
		"completed_by_id": _sanitize_count_dict(raw_c.get("completed_by_id", {}), 1000000000),
		"last_settled_attempt_id": str(raw_c.get("last_settled_attempt_id", "")).strip_edges().left(64),
		"last_settled_contract_id": str(raw_c.get("last_settled_contract_id", "")).strip_edges().left(64),
		"last_settled_bonus_scrap": sanitize_non_neg_float(raw_c.get("last_settled_bonus_scrap", 0.0), 0.0),
		"settled_attempt_ids": [],
	}
	var sids_v: Variant = raw_c.get("settled_attempt_ids", [])
	var clean_sids: Array[String] = []
	var seen: Dictionary = {}
	if sids_v is Array:
		for item: Variant in (sids_v as Array):
			if clean_sids.size() >= 64:
				break
			var ks: String = str(item).strip_edges().left(64)
			if not ks.is_empty() and not seen.has(ks):
				seen[ks] = true
				clean_sids.append(ks)
	out["settled_attempt_ids"] = clean_sids
	return out


static func _sanitize_ledger_account(cur_id: String, raw_acct: Dictionary, is_int_cur: bool) -> Dictionary:
	var cur: float = sanitize_non_neg_float(raw_acct.get("current", 0.0), 0.0)
	if is_int_cur:
		cur = floor(cur + 0.0001)
	var run_e: float = sanitize_non_neg_float(raw_acct.get("run_earned", cur), 0.0)
	if is_int_cur:
		run_e = floor(run_e + 0.0001)
	var life_e: float = maxf(cur, sanitize_non_neg_float(raw_acct.get("lifetime_earned", cur), 0.0))
	if is_int_cur:
		life_e = floor(life_e + 0.0001)
	var peak_b: float = maxf(cur, sanitize_non_neg_float(raw_acct.get("peak_balance", cur), 0.0))
	if is_int_cur:
		peak_b = floor(peak_b + 0.0001)
	var ema_r: float = sanitize_non_neg_float(raw_acct.get("ema_rate", 0.0), 0.0)
	var peak_r: float = maxf(ema_r, sanitize_non_neg_float(raw_acct.get("peak_rate", ema_r), 0.0))
	var unlocked: bool = true if cur_id == "scrap" else (bool(raw_acct.get("unlocked", false)) or cur > 0.0 or life_e > 0.0)
	var discovered: bool = unlocked or bool(raw_acct.get("discovered", false))

	var clean_sb: Dictionary = {}
	var sb_v: Variant = raw_acct.get("source_breakdown", {})
	if sb_v is Dictionary:
		for k: Variant in (sb_v as Dictionary).keys():
			var ks: String = str(k).strip_edges()
			if ks.is_empty():
				continue
			var sv: float = sanitize_non_neg_float((sb_v as Dictionary)[k], 0.0)
			if sv > 0.0:
				clean_sb[ks] = sv

	return {
		"current": cur,
		"run_earned": run_e,
		"lifetime_earned": life_e,
		"peak_balance": peak_b,
		"unlocked": unlocked,
		"discovered": discovered,
		"ema_rate": ema_r,
		"peak_rate": peak_r,
		"source_breakdown": clean_sb,
	}


static func _sanitize_characters_unlocked(val: Variant) -> Array[String]:
	var out: Array[String] = ["slugger"]
	if not (val is Array):
		return out
	for item: Variant in (val as Array):
		var cid: String = str(item).strip_edges().to_lower()
		if VALID_CHARACTER_IDS.has(cid) and not out.has(cid):
			out.append(cid)
	return out


static func _sanitize_active_character_id(val: Variant, unlocked: Array[String]) -> String:
	var cid: String = str(val).strip_edges().to_lower()
	if VALID_CHARACTER_IDS.has(cid) and unlocked.has(cid):
		return cid
	return "slugger"


static func _sanitize_trials_completed(val: Variant) -> Array[String]:
	var out: Array[String] = []
	if not (val is Array):
		return out
	for item: Variant in (val as Array):
		var tid: String = str(item).strip_edges().to_lower()
		if VALID_TRIAL_IDS.has(tid) and not out.has(tid):
			out.append(tid)
	return out


static func _sanitize_crew_roster(val: Variant) -> Dictionary:
	if not (val is Dictionary):
		return {"next_seq": 0, "profiles": []}
	var src: Dictionary = val as Dictionary
	var clean_profiles: Array[Dictionary] = []
	var fav_cnt: int = 0
	var raw_arr: Variant = src.get("profiles", [])
	if raw_arr is Array:
		for item: Variant in (raw_arr as Array):
			if clean_profiles.size() >= 12 or not (item is Dictionary):
				continue
			var p: Dictionary = item as Dictionary
			var ename: String = str(p.get("name", "Hank")).strip_edges().left(24)
			if ename.is_empty():
				continue
			var is_fav: bool = bool(p.get("favorited", false)) and fav_cnt < 3
			if is_fav:
				fav_cnt += 1
			clean_profiles.append({
				"id": str(p.get("id", "emp_%s" % ename.to_lower())).strip_edges().left(32),
				"name": ename,
				"unit_type": sanitize_int(p.get("unit_type", 0), 0, 12, 0),
				"color_hex": str(p.get("color_hex", "#F59E0B")).strip_edges().left(16),
				"trait_id": str(p.get("trait_id", "demolitionist")).strip_edges().to_lower().left(24),
				"xp": sanitize_int(p.get("xp", 0), 0, 1000000000, 0),
				"voxels_destroyed": sanitize_int(p.get("voxels_destroyed", 0), 0, 1000000000, 0),
				"collapses_caused": sanitize_int(p.get("collapses_caused", 0), 0, 1000000000, 0),
				"best_collapse": sanitize_int(p.get("best_collapse", 0), 0, 1000000000, 0),
				"ascensions_served": sanitize_int(p.get("ascensions_served", 0), 0, 1000000, 0),
				"favorited": is_fav,
			})
	return {
		"next_seq": sanitize_int(src.get("next_seq", clean_profiles.size()), 0, 1000000, clean_profiles.size()),
		"profiles": clean_profiles,
	}


static func _sanitize_ascension_history(val: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (val is Array):
		return out
	for item: Variant in (val as Array):
		if out.size() >= 5 or not (item is Dictionary):
			continue
		var d: Dictionary = item as Dictionary
		out.append({
			"asc_num": sanitize_int(d.get("asc_num", 1), 1, 1000000, 1),
			"clear_sec": sanitize_non_neg_float(d.get("clear_sec", 0.0), 0.0, 864000.0),
			"buildings": sanitize_int(d.get("buildings", 0), 0, 1000000, 0),
			"max_collapse": sanitize_int(d.get("max_collapse", 0), 0, 1000000000, 0),
			"peak_sps": sanitize_non_neg_float(d.get("peak_sps", 0.0), 0.0),
			"voxels": sanitize_int(d.get("voxels", 0), 0, 1000000000, 0),
		})
	return out


static func _sanitize_stage_flag_dict(val: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (val is Dictionary):
		return out
	for k: Variant in (val as Dictionary).keys():
		if not bool((val as Dictionary)[k]):
			continue
		var st: int = sanitize_int(k, 0, 1000000, -1)
		if st >= 0:
			out[str(st)] = true
	return out


static func _sanitize_count_dict(val: Variant, max_count: int) -> Dictionary:
	var out: Dictionary = {}
	if not (val is Dictionary):
		return out
	for k: Variant in (val as Dictionary).keys():
		var ks: String = str(k).strip_edges()
		if ks.is_empty():
			continue
		var c: int = sanitize_int((val as Dictionary)[k], 0, max_count, 0)
		if c > 0:
			out[ks] = c
	return out


static func _sanitize_clamped_float(val: Variant, min_val: float, max_val: float, default_val: float) -> float:
	if val is float or val is int:
		var f: float = float(val)
		return default_val if (is_nan(f) or is_inf(f)) else clampf(f, min_val, max_val)
	if val is String:
		var s: String = (val as String).strip_edges().to_lower()
		if s.is_valid_float() and s != "nan" and s != "inf" and s != "+inf" and s != "-inf" and s != "infinity" and s != "-infinity":
			var fs: float = s.to_float()
			return default_val if (is_nan(fs) or is_inf(fs)) else clampf(fs, min_val, max_val)
	return default_val


static func sanitize_non_neg_float(val: Variant, default_val: float = 0.0, max_val: float = MAX_CURRENCY_VALUE) -> float:
	if val is float or val is int:
		var f: float = float(val)
		if is_nan(f) or is_inf(f) or f < 0.0:
			return default_val
		return minf(f, max_val)
	if val is String:
		var s: String = (val as String).strip_edges().to_lower()
		if s.is_empty() or s == "nan" or s == "inf" or s == "+inf" or s == "-inf" or s == "infinity" or s == "-infinity":
			return default_val
		if s.is_valid_float():
			var fs: float = s.to_float()
			if is_nan(fs) or is_inf(fs) or fs < 0.0:
				return default_val
			return minf(fs, max_val)
	return default_val


static func sanitize_int(val: Variant, min_val: int, max_val: int, default_val: int) -> int:
	if val is int:
		return clampi(val as int, min_val, max_val)
	if val is float:
		var f: float = val as float
		if is_nan(f) or is_inf(f):
			return default_val
		if f < float(min_val):
			return min_val
		if f > float(max_val):
			return max_val
		return int(floor(f))
	if val is String:
		var s: String = (val as String).strip_edges().to_lower()
		if s.is_empty() or s == "nan" or s == "inf" or s == "+inf" or s == "-inf" or s == "infinity" or s == "-infinity":
			return default_val
		if s.is_valid_int():
			return clampi(s.to_int(), min_val, max_val)
		if s.is_valid_float():
			var fs: float = s.to_float()
			if is_nan(fs) or is_inf(fs):
				return default_val
			if fs < float(min_val):
				return min_val
			if fs > float(max_val):
				return max_val
			return int(floor(fs))
	return default_val
