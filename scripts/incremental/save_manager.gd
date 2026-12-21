class_name SaveManager
extends RefCounted

## Hardened Atomic JSON Persistence (schema = 2 with seamless v1 -> v2 migration):
## - Integrity Envelope + SHA-256 Checksum verified via String.sha256_text()
## - Rotating Atomic Backups (primary + .bak1, .bak2, .bak3) with write -> flush -> read-back verify -> rotate -> atomic rename
## - Strict Schema Validation & Sanitization (rejects malformed payloads; clamps NaN/Inf/negative currencies & invalid levels)
## - Automatic Corruption Recovery walking primary -> .bak1 -> .bak2 -> .bak3
## - Independent Steam Cloud Conflict Resolution (strictly higher progression: total_ascensions -> lifetime_scrap -> saved_at_unix)
## - Clock-skew-safe Offline Idle Progress payout.

const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")

const ENVELOPE_VERSION: int = 1
const SAVE_SCHEMA_VERSION: int = 2
const MAX_BACKUPS: int = 3
const MAX_UPGRADE_LEVEL_FALLBACK: int = 100000
const MAX_CURRENCY_VALUE: float = 1e300
const MAX_UNIX_TIMESTAMP: float = 4102444800.0 # Year 2100 sanity ceiling
const SAVE_FILENAME := "incremental_save.json"
const LOCAL_SAVE_PATH := "user://incremental_save.json"
const LOCAL_TMP_PATH := "user://incremental_save.json.tmp"
const MIN_OFFLINE_PAYOUT_SEC: float = 30.0
const EXPORT_PREFIX := "VS1:"
const MAX_IMPORT_STRING_BYTES: int = 2097152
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
	"eq_gloves_thunderclap": "gloves",
	"eq_gloves_chalk_grip": "gloves",
	"eq_helmet_foremans_crown": "helmet",
	"eq_helmet_hard_hat": "helmet",
	"eq_boots_aftershock": "boots",
	"eq_boots_steel_toe": "boots",
	"eq_pack_pocket_reactor": "backpack",
	"eq_pack_capacitor_satchel": "backpack",
}
const VALID_EQUIPMENT_SLOTS: PackedStringArray = [
	"bat",
	"gloves",
	"helmet",
	"boots",
	"backpack",
]

static var _save_path_override: String = ""


static func set_save_path_override(path: String) -> void:
	## Redirects local save/tmp/backup I/O to an isolated path (for automated tests).
	_save_path_override = path.strip_edges()


static func clear_save_path_override() -> void:
	_save_path_override = ""


static func get_active_save_path() -> String:
	return _save_path_override if not _save_path_override.is_empty() else LOCAL_SAVE_PATH


static func get_tmp_path(base_path: String = "") -> String:
	var p: String = base_path if not base_path.is_empty() else get_active_save_path()
	return p + ".tmp"


static func get_backup_path(slot: int, base_path: String = "") -> String:
	var p: String = base_path if not base_path.is_empty() else get_active_save_path()
	return "%s.bak%d" % [p, clampi(slot, 1, MAX_BACKUPS)]


static func save_game(sim: Object, steam_bridge: Node = null) -> bool:
	var saved_at_unix: int = int(Time.get_unix_time_from_system())
	var raw_payload: Dictionary = _build_raw_payload_from_sim(sim, saved_at_unix)
	if raw_payload.is_empty():
		return false

	var validated: Dictionary = _validate_and_sanitize_payload(raw_payload)
	if validated.is_empty():
		return false
	var clean_payload: Dictionary = validated["payload"]
	var envelope: Dictionary = wrap_envelope(clean_payload, saved_at_unix)
	var expected_sha: String = str(envelope["sha256"])
	var envelope_text: String = JSON.stringify(envelope, "", true)

	var ok: bool = _write_local_atomic_with_backups(envelope_text, expected_sha, get_active_save_path())
	var bridge: SteamBridgeScript = steam_bridge as SteamBridgeScript
	if ok and bridge != null:
		# SteamBridge persists strictly to Steam Remote Storage (never local disk)
		bridge.save_cloud_json(SAVE_FILENAME, envelope_text)
	return ok


static func _build_raw_payload_from_sim(
	sim: Object,
	saved_at_unix: int,
	settings_override: Dictionary = {}
) -> Dictionary:
	if sim == null:
		return {}
	var econ: EconomyStateScript = sim.get("economy") as EconomyStateScript
	if econ == null:
		return {}

	var econ_dict: Dictionary = econ.to_dict()
	var raw_payload: Dictionary = {
		"schema": SAVE_SCHEMA_VERSION,
		"saved_unix": float(saved_at_unix),
		"stage_number": maxi(1, int(sim.get("stage_number"))) if "stage_number" in sim else 1,
		"material_tier": maxi(1, int(sim.get("material_tier"))) if "material_tier" in sim else 1,
		"high_score": maxi(0, int(sim.get("high_score"))) if "high_score" in sim else 0,
		"highest_stage_cleared": maxi(0, int(econ_dict.get("highest_stage_cleared", 0))),
		"highest_post_asc_stage": maxi(0, int(econ_dict.get("highest_post_asc_stage", 0))),
		"first_clear_stages": econ_dict.get("first_clear_stages", {}),
		"refinery_counts": econ_dict.get("refinery_counts", {}),
		"ledger": econ_dict.get("ledger", {}),
		"economy": econ_dict,
	}
	if "contracts" in sim:
		var c_obj: ContractStateScript = sim.get("contracts") as ContractStateScript
		if c_obj != null:
			var c_data: Dictionary = c_obj.serialize()
			raw_payload["contracts"] = c_data

	# Milestone 4 optional analytics & cosmetics (read from econ_dict or sim if present)
	if econ_dict.has("stage_records"):
		raw_payload["stage_records"] = econ_dict["stage_records"]
	elif "stage_records" in sim and sim.get("stage_records") is Dictionary:
		raw_payload["stage_records"] = sim.get("stage_records")
	if econ_dict.has("avg_clear_sec"):
		raw_payload["avg_clear_sec"] = econ_dict["avg_clear_sec"]
	elif "avg_clear_sec" in sim:
		raw_payload["avg_clear_sec"] = sim.get("avg_clear_sec")
	if econ_dict.has("total_clears_timed"):
		raw_payload["total_clears_timed"] = econ_dict["total_clears_timed"]
	elif "total_clears_timed" in sim:
		raw_payload["total_clears_timed"] = sim.get("total_clears_timed")
	if econ_dict.has("best_scrap_per_sec"):
		raw_payload["best_scrap_per_sec"] = econ_dict["best_scrap_per_sec"]
	if econ_dict.has("cosmetic_trail_id"):
		raw_payload["cosmetic_trail_id"] = econ_dict["cosmetic_trail_id"]
	if econ_dict.has("unlocked_trails"):
		raw_payload["unlocked_trails"] = econ_dict["unlocked_trails"]
	if econ_dict.has("evolutions_unlocked"):
		raw_payload["evolutions_unlocked"] = econ_dict["evolutions_unlocked"]
	if econ_dict.has("active_evolutions"):
		raw_payload["active_evolutions"] = econ_dict["active_evolutions"]
	if econ_dict.has("bosses_defeated"):
		raw_payload["bosses_defeated"] = econ_dict["bosses_defeated"]
	if econ_dict.has("boss_records"):
		raw_payload["boss_records"] = econ_dict["boss_records"]
	if econ_dict.has("prestige_ranks"):
		raw_payload["prestige_ranks"] = econ_dict["prestige_ranks"]
	if econ_dict.has("foreman_config"):
		raw_payload["foreman_config"] = econ_dict["foreman_config"]
	if econ_dict.has("equipment_owned"):
		raw_payload["equipment_owned"] = econ_dict["equipment_owned"]
	if econ_dict.has("equipped_gear"):
		raw_payload["equipped_gear"] = econ_dict["equipped_gear"]
	if econ_dict.has("collection"):
		raw_payload["collection"] = econ_dict["collection"]

	if not settings_override.is_empty():
		raw_payload["settings"] = settings_override
	elif "settings" in sim and sim.get("settings") is Dictionary:
		raw_payload["settings"] = sim.get("settings")
	elif econ_dict.has("settings") and econ_dict["settings"] is Dictionary:
		raw_payload["settings"] = econ_dict["settings"]

	if "daily_records" in sim and sim.get("daily_records") is Dictionary:
		raw_payload["daily_records"] = sim.get("daily_records")

	return raw_payload


static func load_game(sim: Object, steam_bridge: Node = null, apply_offline_payout: bool = true) -> Dictionary:
	var empty_result: Dictionary = {
		"loaded": false,
		"offline_seconds": 0.0,
		"offline_scrap": 0.0,
		"schema": 0,
		"source": "none",
		"recovered_from_backup": false,
		"backup_slot": 0,
		"migrated_from_v1": false,
		"conflict_resolved": false,
	}
	if sim == null:
		return empty_result
	var econ: EconomyStateScript = sim.get("economy") as EconomyStateScript
	if econ == null:
		return empty_result

	# 1. Load local save independently (with automatic primary -> .bak1 -> .bak2 -> .bak3 recovery)
	var local_candidate: Dictionary = _load_local_with_recovery(get_active_save_path())

	# 2. Load Steam Cloud save independently (verified integrity envelope required)
	var cloud_candidate: Dictionary = {}
	var bridge: SteamBridgeScript = steam_bridge as SteamBridgeScript
	if bridge != null:
		var cloud_text: String = bridge.load_cloud_json(SAVE_FILENAME)
		if not cloud_text.strip_edges().is_empty():
			var parsed_cloud: Dictionary = parse_and_verify(cloud_text, false)
			if bool(parsed_cloud.get("valid", false)):
				cloud_candidate = parsed_cloud
				cloud_candidate["source"] = "cloud"
				cloud_candidate["recovered_from_backup"] = false
				cloud_candidate["backup_slot"] = 0

	# 3. Deterministic Cloud Conflict Resolution
	var chosen: Dictionary = _resolve_conflict(local_candidate, cloud_candidate)
	if chosen.is_empty():
		return empty_result

	var best_dict: Dictionary = chosen["payload"] as Dictionary
	var econ_dict: Dictionary = (best_dict["economy"] as Dictionary).duplicate(true)

	econ.from_dict(econ_dict)
	if "contracts" in sim:
		var c_obj: ContractStateScript = sim.get("contracts") as ContractStateScript
		if c_obj != null:
			if best_dict.has("contracts") and best_dict["contracts"] is Dictionary:
				c_obj.deserialize((best_dict["contracts"] as Dictionary).duplicate(true))
			c_obj.configure_flags(econ.contracts_enabled, econ.hide_contract_offers)
	if "stage_number" in sim:
		sim.set("stage_number", maxi(1, int(best_dict.get("stage_number", 1))))
	if "material_tier" in sim:
		sim.set("material_tier", maxi(1, int(best_dict.get("material_tier", 1))))
	if "high_score" in sim:
		sim.set("high_score", maxi(int(sim.get("high_score")), int(best_dict.get("high_score", 0))))
	if "stage_records" in sim and best_dict.has("stage_records") and best_dict["stage_records"] is Dictionary:
		sim.set("stage_records", (best_dict["stage_records"] as Dictionary).duplicate(true))
	if "avg_clear_sec" in sim and best_dict.has("avg_clear_sec"):
		sim.set("avg_clear_sec", float(best_dict.get("avg_clear_sec", 0.0)))
	if "total_clears_timed" in sim and best_dict.has("total_clears_timed"):
		sim.set("total_clears_timed", int(best_dict.get("total_clears_timed", 0)))

	var saved_unix: float = float(chosen.get("saved_at_unix", 0))
	if saved_unix <= 0.0:
		saved_unix = float(best_dict.get("saved_unix", 0.0))
	var now_unix: float = Time.get_unix_time_from_system()
	var max_hours: float = clampf(econ.cached_offline_hours, 0.0, 24.0)
	var eff: float = clampf(econ.cached_offline_eff, 0.0, 1.0)
	var saved_rate: float = _sanitize_non_neg_float(econ.ema_scrap_per_sec, 0.0)

	# Guard strictly against backward clock skew or missing timestamps
	var elapsed: float = 0.0
	if saved_unix > 1000000.0 and now_unix > saved_unix:
		elapsed = clampf(now_unix - saved_unix, 0.0, max_hours * 3600.0)

	var offline_scrap: float = 0.0
	if apply_offline_payout and elapsed >= MIN_OFFLINE_PAYOUT_SEC and saved_rate > 0.05:
		offline_scrap = elapsed * saved_rate * eff
		if is_nan(offline_scrap) or is_inf(offline_scrap) or offline_scrap < 0.0:
			offline_scrap = 0.0
		else:
			econ.add_offline_scrap(offline_scrap)

	var loaded_daily: Dictionary = (best_dict.get("daily_records", {}) as Dictionary).duplicate(true) if best_dict.get("daily_records") is Dictionary else {}
	if "daily_records" in sim and not loaded_daily.is_empty():
		sim.set("daily_records", loaded_daily)

	return {
		"loaded": true,
		"offline_seconds": elapsed,
		"offline_scrap": offline_scrap,
		"schema": int(best_dict.get("schema", SAVE_SCHEMA_VERSION)),
		"source": str(chosen.get("source", "local")),
		"recovered_from_backup": bool(chosen.get("recovered_from_backup", false)),
		"backup_slot": int(chosen.get("backup_slot", 0)),
		"migrated_from_v1": bool(chosen.get("migrated_from_v1", false)),
		"conflict_resolved": bool(chosen.get("conflict_resolved", false)),
		"settings": (best_dict.get("settings", {}) as Dictionary).duplicate(true) if best_dict.get("settings") is Dictionary else {},
		"daily_records": loaded_daily,
	}


static func export_save_string(payload: Dictionary) -> String:
	## Produces a portable, clipboard-safe SHA-256-signed save string ("VS1:<base64>").
	## Accepts either a raw save payload Dictionary or a pre-wrapped envelope Dictionary.
	if payload.is_empty():
		return ""

	var raw_inner: Variant = payload
	var explicit_ts: int = -1
	if payload.has("envelope_version") and payload.has("payload") and payload["payload"] is Dictionary:
		raw_inner = payload["payload"]
		explicit_ts = _sanitize_int(payload.get("saved_at_unix", -1), -1, int(MAX_UNIX_TIMESTAMP), -1)

	var validated: Dictionary = _validate_and_sanitize_payload(raw_inner)
	if validated.is_empty():
		return ""

	var clean_payload: Dictionary = validated["payload"] as Dictionary
	if explicit_ts <= 0:
		explicit_ts = _sanitize_int(clean_payload.get("saved_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
	if explicit_ts <= 0:
		explicit_ts = int(Time.get_unix_time_from_system())

	var envelope: Dictionary = wrap_envelope(clean_payload, explicit_ts)
	var envelope_json: String = JSON.stringify(envelope, "", true)
	var encoded: String = Marshalls.raw_to_base64(envelope_json.to_utf8_buffer())
	return EXPORT_PREFIX + encoded


static func export_from_sim(sim: Object, settings_override: Dictionary = {}) -> String:
	var saved_at_unix: int = int(Time.get_unix_time_from_system())
	var raw_payload: Dictionary = _build_raw_payload_from_sim(sim, saved_at_unix, settings_override)
	if raw_payload.is_empty():
		return ""
	return export_save_string(raw_payload)


static func export_current_save() -> String:
	var local_candidate: Dictionary = _load_local_with_recovery(get_active_save_path())
	if local_candidate.is_empty() or not bool(local_candidate.get("valid", false)):
		return ""
	return export_save_string(local_candidate["payload"] as Dictionary)


static func validate_import_string(encoded: String) -> Dictionary:
	## Strictly non-mutating verification & UI preview of an exported save string.
	## Verifies prefix/Base64 encoding, SHA-256 integrity envelope, timestamp consistency,
	## and strict v2 schema sanitization without touching disk or cloud storage.
	var invalid: Dictionary = {
		"valid": false,
		"reason": "empty",
		"schema": 0,
		"saved_at_unix": 0,
		"sha256": "",
		"migrated_from_v1": false,
		"payload": {},
		"preview": {},
	}
	var trimmed: String = encoded.strip_edges()
	if trimmed.is_empty():
		return invalid
	if trimmed.length() > MAX_IMPORT_STRING_BYTES:
		invalid["reason"] = "too_large"
		return invalid

	var decoded_json: String = ""
	if trimmed.begins_with(EXPORT_PREFIX):
		var b64_raw: String = trimmed.substr(EXPORT_PREFIX.length())
		var b64_clean: String = _strip_whitespace(b64_raw)
		if b64_clean.is_empty() or not _is_valid_base64(b64_clean):
			invalid["reason"] = "invalid_base64"
			return invalid
		var raw_bytes: PackedByteArray = Marshalls.base64_to_raw(b64_clean)
		if raw_bytes.is_empty() or raw_bytes.size() > MAX_IMPORT_STRING_BYTES:
			invalid["reason"] = "invalid_base64"
			return invalid
		decoded_json = raw_bytes.get_string_from_utf8()
		if decoded_json.strip_edges().is_empty():
			invalid["reason"] = "invalid_utf8"
			return invalid
	elif trimmed.begins_with("{"):
		decoded_json = trimmed
	else:
		invalid["reason"] = "invalid_prefix"
		return invalid

	var verified: Dictionary = parse_and_verify(decoded_json, false)
	if not bool(verified.get("valid", false)):
		invalid["reason"] = str(verified.get("reason", "invalid_envelope"))
		return invalid

	var clean_payload: Dictionary = verified["payload"] as Dictionary
	var ts: int = int(verified.get("saved_at_unix", 0))
	var sha_hex: String = compute_payload_sha256(clean_payload)
	return {
		"valid": true,
		"reason": "ok",
		"schema": int(clean_payload.get("schema", SAVE_SCHEMA_VERSION)),
		"saved_at_unix": ts,
		"sha256": sha_hex,
		"migrated_from_v1": bool(verified.get("migrated_from_v1", false)),
		"payload": clean_payload,
		"preview": _build_import_preview(clean_payload, ts),
	}


static func import_save_string(encoded: String, steam_bridge: Node = null) -> Dictionary:
	## Validates an exported save string via SHA-256, rotates the current local save into
	## .bak1 (preserving rollback safety), atomically writes the imported save, and syncs
	## to Steam Cloud if steam_bridge is online.
	var validation: Dictionary = validate_import_string(encoded)
	if not bool(validation.get("valid", false)):
		return {
			"ok": false,
			"reason": str(validation.get("reason", "invalid")),
			"backed_up": false,
			"preview": {},
			"payload": {},
			"saved_at_unix": 0,
		}

	var clean_payload: Dictionary = validation["payload"] as Dictionary
	var ts: int = int(validation.get("saved_at_unix", 0))
	if ts <= 0:
		ts = int(Time.get_unix_time_from_system())

	var envelope: Dictionary = wrap_envelope(clean_payload, ts)
	var expected_sha: String = str(envelope["sha256"])
	var envelope_text: String = JSON.stringify(envelope, "", true)

	var base_path: String = get_active_save_path()
	var had_existing: bool = FileAccess.file_exists(base_path)
	var ok: bool = _write_local_atomic_with_backups(envelope_text, expected_sha, base_path)
	var backed_up: bool = ok and had_existing and FileAccess.file_exists(get_backup_path(1, base_path))

	var bridge: SteamBridgeScript = steam_bridge as SteamBridgeScript
	if ok and bridge != null:
		bridge.save_cloud_json(SAVE_FILENAME, envelope_text)

	return {
		"ok": ok,
		"reason": "ok" if ok else "write_failed",
		"backed_up": backed_up,
		"preview": validation["preview"],
		"payload": clean_payload,
		"saved_at_unix": ts,
	}


static func _build_import_preview(clean_payload: Dictionary, saved_at_unix: int) -> Dictionary:
	var econ: Dictionary = clean_payload.get("economy", {}) as Dictionary
	return {
		"stage_number": int(clean_payload.get("stage_number", 1)),
		"material_tier": int(clean_payload.get("material_tier", 1)),
		"high_score": int(clean_payload.get("high_score", 0)),
		"highest_stage_cleared": int(clean_payload.get("highest_stage_cleared", 0)),
		"scrap": float(econ.get("scrap", 0.0)),
		"lifetime_scrap": float(econ.get("lifetime_scrap", 0.0)),
		"core_shards": int(econ.get("core_shards", 0)),
		"demolition_permits": int(econ.get("demolition_permits", 0)),
		"total_ascensions": int(econ.get("total_ascensions", 0)),
		"plot_tier_unlocked": int(econ.get("plot_tier_unlocked", 0)),
		"best_scrap_per_sec": float(econ.get("best_scrap_per_sec", 0.0)),
		"cosmetic_trail_id": str(econ.get("cosmetic_trail_id", "default")),
		"saved_at_unix": saved_at_unix,
	}


static func reset_save(steam_bridge: Node = null) -> void:
	var base_path: String = get_active_save_path()
	_remove_file_if_exists(base_path)
	_remove_file_if_exists(get_tmp_path(base_path))
	for slot: int in range(1, MAX_BACKUPS + 1):
		_remove_file_if_exists(get_backup_path(slot, base_path))
	var bridge: SteamBridgeScript = steam_bridge as SteamBridgeScript
	if bridge != null:
		bridge.save_cloud_json(SAVE_FILENAME, "")


static func wrap_envelope(payload: Dictionary, saved_at_unix: int = -1) -> Dictionary:
	var payload_copy: Dictionary = payload.duplicate(true)
	var ts: int = saved_at_unix if saved_at_unix >= 0 else int(Time.get_unix_time_from_system())
	if saved_at_unix >= 0 or not payload_copy.has("saved_unix"):
		payload_copy["saved_unix"] = float(ts)
	else:
		var existing_ts: int = _sanitize_int(payload_copy.get("saved_unix", ts), 0, int(MAX_UNIX_TIMESTAMP), ts)
		if existing_ts > 0:
			ts = existing_ts
	var canonical_payload: Dictionary = _canonicalize_for_hash(payload_copy) as Dictionary
	var sha: String = JSON.stringify(canonical_payload, "", true).sha256_text()
	return {
		"envelope_version": ENVELOPE_VERSION,
		"sha256": sha,
		"saved_at_unix": ts,
		"payload": canonical_payload,
	}


static func compute_payload_sha256(payload: Dictionary) -> String:
	var canonical_payload: Variant = _canonicalize_for_hash(payload)
	return JSON.stringify(canonical_payload, "", true).sha256_text()


static func parse_and_verify(json_text: String, allow_legacy_unenveloped: bool = true) -> Dictionary:
	var invalid: Dictionary = {
		"valid": false,
		"reason": "empty",
		"payload": {},
		"saved_at_unix": 0,
		"migrated_from_v1": false,
		"enveloped": false,
	}
	if json_text.strip_edges().is_empty():
		return invalid

	var parser := JSON.new()
	var err: Error = parser.parse(json_text)
	if err != OK:
		invalid["reason"] = "json_parse_error"
		return invalid

	var parsed: Variant = parser.data
	if not (parsed is Dictionary):
		invalid["reason"] = "root_not_dict"
		return invalid
	var root: Dictionary = parsed as Dictionary

	var has_envelope_markers: bool = (
		root.has("envelope_version")
		or root.has("sha256")
		or root.has("payload")
	)

	if has_envelope_markers:
		if not (root.has("envelope_version") and root.has("sha256") and root.has("payload")):
			invalid["reason"] = "incomplete_envelope"
			return invalid

		var env_ver_v: Variant = root.get("envelope_version")
		if not (env_ver_v is int or env_ver_v is float):
			invalid["reason"] = "bad_envelope_version"
			return invalid
		if is_nan(float(env_ver_v)) or is_inf(float(env_ver_v)) or int(env_ver_v) != ENVELOPE_VERSION:
			invalid["reason"] = "unsupported_envelope_version"
			return invalid

		var sha_v: Variant = root.get("sha256")
		if not (sha_v is String) or not _is_valid_sha256_hex(sha_v as String):
			invalid["reason"] = "invalid_sha256_format"
			return invalid

		var payload_v: Variant = root.get("payload")
		if not (payload_v is Dictionary):
			invalid["reason"] = "payload_not_dict"
			return invalid

		var expected_sha: String = (sha_v as String).to_lower()
		var actual_sha: String = compute_payload_sha256(payload_v as Dictionary)
		if actual_sha != expected_sha:
			invalid["reason"] = "sha256_mismatch"
			return invalid

		var validated: Dictionary = _validate_and_sanitize_payload(payload_v)
		if validated.is_empty():
			invalid["reason"] = "schema_validation_failed"
			return invalid

		var clean_payload: Dictionary = validated["payload"] as Dictionary
		var env_ts: int = _sanitize_int(root.get("saved_at_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
		var payload_ts: int = _sanitize_int(clean_payload.get("saved_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
		if env_ts > 0 and payload_ts > 0 and absi(env_ts - payload_ts) > 2:
			invalid["reason"] = "timestamp_mismatch"
			return invalid
		var ts: int = payload_ts if payload_ts > 0 else env_ts

		return {
			"valid": true,
			"reason": "ok",
			"payload": clean_payload,
			"saved_at_unix": ts,
			"migrated_from_v1": bool(validated.get("migrated_from_v1", false)),
			"enveloped": true,
		}

	# Legacy un-enveloped save fallback (for pre-hardening local v1/v2 saves)
	if not allow_legacy_unenveloped:
		invalid["reason"] = "missing_envelope"
		return invalid

	var legacy_validated: Dictionary = _validate_and_sanitize_payload(root)
	if legacy_validated.is_empty():
		invalid["reason"] = "legacy_schema_invalid"
		return invalid

	var legacy_payload: Dictionary = legacy_validated["payload"] as Dictionary
	var legacy_ts: int = _sanitize_int(legacy_payload.get("saved_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
	return {
		"valid": true,
		"reason": "ok_legacy",
		"payload": legacy_payload,
		"saved_at_unix": legacy_ts,
		"migrated_from_v1": bool(legacy_validated.get("migrated_from_v1", false)),
		"enveloped": false,
	}


static func _write_local_atomic_with_backups(
	envelope_text: String,
	expected_sha256: String,
	base_path: String
) -> bool:
	var tmp_path: String = get_tmp_path(base_path)
	var abs_primary: String = ProjectSettings.globalize_path(base_path)
	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path)

	# Ensure parent directory exists
	var parent_dir: String = abs_primary.get_base_dir()
	if not parent_dir.is_empty() and not DirAccess.dir_exists_absolute(parent_dir):
		var mk_err: Error = DirAccess.make_dir_recursive_absolute(parent_dir)
		if mk_err != OK:
			return false

	# Step 1: Write to .tmp, flush & close
	var f: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(envelope_text)
	f.flush()
	var write_err: Error = f.get_error()
	f.close()
	if write_err != OK:
		_remove_file_if_exists(tmp_path)
		return false

	# Step 2: Re-read .tmp & verify JSON parse + SHA-256 + schema BEFORE touching primary/backups
	var read_back: String = _read_file_text(tmp_path)
	var verified: Dictionary = parse_and_verify(read_back, false)
	if not bool(verified.get("valid", false)):
		_remove_file_if_exists(tmp_path)
		return false
	var rb_parser := JSON.new()
	if rb_parser.parse(read_back) != OK or not (rb_parser.data is Dictionary):
		_remove_file_if_exists(tmp_path)
		return false
	var rb_sha: String = str((rb_parser.data as Dictionary).get("sha256", "")).to_lower()
	if rb_sha != expected_sha256.to_lower():
		_remove_file_if_exists(tmp_path)
		return false

	# Step 3: Rotate backups (.bak2 -> .bak3, .bak1 -> .bak2, primary -> .bak1)
	# Only rotate existing primary into .bak1 if primary is valid, so a corrupted primary
	# never poisons the backup ring.
	if FileAccess.file_exists(base_path):
		var cur_primary_text: String = _read_file_text(base_path)
		var cur_valid: Dictionary = parse_and_verify(cur_primary_text, true)
		if bool(cur_valid.get("valid", false)):
			for slot: int in range(MAX_BACKUPS - 1, 0, -1):
				var src_bak: String = get_backup_path(slot, base_path)
				var dst_bak: String = get_backup_path(slot + 1, base_path)
				if FileAccess.file_exists(src_bak):
					DirAccess.rename_absolute(
						ProjectSettings.globalize_path(src_bak),
						ProjectSettings.globalize_path(dst_bak)
					)
			var abs_bak1: String = ProjectSettings.globalize_path(get_backup_path(1, base_path))
			DirAccess.rename_absolute(abs_primary, abs_bak1)

	# Step 4: Atomic promotion (.tmp -> primary)
	var rename_err: Error = DirAccess.rename_absolute(abs_tmp, abs_primary)
	if rename_err != OK:
		# Attempt recovery of primary from .bak1 if primary disappeared during rotation
		var bak1_path: String = get_backup_path(1, base_path)
		if not FileAccess.file_exists(base_path) and FileAccess.file_exists(bak1_path):
			DirAccess.rename_absolute(ProjectSettings.globalize_path(bak1_path), abs_primary)
		return false

	return true


static func _load_local_with_recovery(base_path: String) -> Dictionary:
	# Try primary save first
	if FileAccess.file_exists(base_path):
		var primary_text: String = _read_file_text(base_path)
		var parsed_primary: Dictionary = parse_and_verify(primary_text, true)
		if bool(parsed_primary.get("valid", false)):
			parsed_primary["source"] = "local"
			parsed_primary["recovered_from_backup"] = false
			parsed_primary["backup_slot"] = 0
			return parsed_primary

	# Primary missing, truncated, invalid JSON, or failed SHA-256 -> walk .bak1 -> .bak2 -> .bak3
	for slot: int in range(1, MAX_BACKUPS + 1):
		var bak_path: String = get_backup_path(slot, base_path)
		if not FileAccess.file_exists(bak_path):
			continue
		var bak_text: String = _read_file_text(bak_path)
		var parsed_bak: Dictionary = parse_and_verify(bak_text, true)
		if bool(parsed_bak.get("valid", false)):
			parsed_bak["source"] = "local"
			parsed_bak["recovered_from_backup"] = true
			parsed_bak["backup_slot"] = slot
			return parsed_bak

	return {}


static func _resolve_conflict(local_entry: Dictionary, cloud_entry: Dictionary) -> Dictionary:
	var has_local: bool = not local_entry.is_empty() and bool(local_entry.get("valid", false))
	var has_cloud: bool = not cloud_entry.is_empty() and bool(cloud_entry.get("valid", false))

	if not has_local and not has_cloud:
		return {}
	if has_local and not has_cloud:
		var out_l: Dictionary = local_entry.duplicate()
		out_l["conflict_resolved"] = false
		return out_l
	if has_cloud and not has_local:
		var out_c: Dictionary = cloud_entry.duplicate()
		out_c["conflict_resolved"] = false
		return out_c

	# Both local and cloud are verified valid -> deterministic strictly-higher progression comparator:
	# 1) total_ascensions
	# 2) lifetime_scrap
	# 3) saved_at_unix
	# Ties favor local so stale/identical cloud blobs never overwrite local progress.
	var local_prog: Dictionary = _extract_progression_key(local_entry)
	var cloud_prog: Dictionary = _extract_progression_key(cloud_entry)

	var cloud_wins: bool = false
	var l_asc: int = int(local_prog["total_ascensions"])
	var c_asc: int = int(cloud_prog["total_ascensions"])
	if c_asc != l_asc:
		cloud_wins = (c_asc > l_asc)
	else:
		var l_life: float = float(local_prog["lifetime_scrap"])
		var c_life: float = float(cloud_prog["lifetime_scrap"])
		if absf(c_life - l_life) > 1e-6:
			cloud_wins = (c_life > l_life)
		else:
			var l_ts: int = int(local_prog["saved_at_unix"])
			var c_ts: int = int(cloud_prog["saved_at_unix"])
			cloud_wins = (c_ts > l_ts)

	var winner: Dictionary = cloud_entry.duplicate() if cloud_wins else local_entry.duplicate()
	winner["conflict_resolved"] = true
	return winner


static func _extract_progression_key(entry: Dictionary) -> Dictionary:
	var payload: Dictionary = entry.get("payload", {}) as Dictionary
	var econ: Dictionary = payload.get("economy", {}) as Dictionary
	var asc: int = _sanitize_int(econ.get("total_ascensions", 0), 0, 1000000, 0)
	var life: float = _sanitize_non_neg_float(econ.get("lifetime_scrap", 0.0), 0.0)
	var ledger_v: Variant = econ.get("ledger", {})
	if ledger_v is Dictionary:
		var scrap_acct_v: Variant = (ledger_v as Dictionary).get("scrap", {})
		if scrap_acct_v is Dictionary:
			var l_life: float = _sanitize_non_neg_float((scrap_acct_v as Dictionary).get("lifetime_earned", 0.0), 0.0)
			life = maxf(life, l_life)
	var ts: int = _sanitize_int(entry.get("saved_at_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
	if ts <= 0:
		ts = _sanitize_int(payload.get("saved_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
	return {
		"total_ascensions": asc,
		"lifetime_scrap": life,
		"saved_at_unix": ts,
	}


static func _validate_and_sanitize_payload(raw_payload: Variant) -> Dictionary:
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

	# Reject wrong structural types on nested sections
	if raw_econ.has("levels") and not (raw_econ["levels"] is Dictionary):
		return {}
	if raw_econ.has("ledger") and raw_econ["ledger"] != null and not (raw_econ["ledger"] is Dictionary):
		return {}
	if src.has("ledger") and src["ledger"] != null and not (src["ledger"] is Dictionary):
		return {}

	var stage_number: int = _sanitize_int(src.get("stage_number", 1), 1, 1000000, 1)
	var material_tier: int = _sanitize_int(src.get("material_tier", 1), 1, 1000000, 1)
	var high_score: int = _sanitize_int(src.get("high_score", 0), 0, 9007199254740991, 0)
	var saved_unix: float = _sanitize_non_neg_float(src.get("saved_unix", 0.0), 0.0, MAX_UNIX_TIMESTAMP)

	var total_ascensions: int = _sanitize_int(raw_econ.get("total_ascensions", 0), 0, 1000000, 0)
	var default_cleared: int = maxi(0, stage_number - 1) if raw_schema == 1 else 0
	var highest_stage_cleared: int = _sanitize_int(
		raw_econ.get("highest_stage_cleared", src.get("highest_stage_cleared", default_cleared)),
		0, 1000000, default_cleared
	)
	var highest_post_asc_stage: int = _sanitize_int(
		raw_econ.get("highest_post_asc_stage", src.get("highest_post_asc_stage", 0)),
		0, 1000000, 0
	)
	var total_refinery_transmutes: int = _sanitize_int(raw_econ.get("total_refinery_transmutes", 0), 0, 1000000000, 0)
	var plot_tier_unlocked: int = _sanitize_int(raw_econ.get("plot_tier_unlocked", 0), 0, 3, 0)
	var farm_current_tier: bool = bool(raw_econ.get("farm_current_tier", false))
	var auto_advance_enabled: bool = bool(raw_econ.get("auto_advance_enabled", true))
	var contracts_enabled: bool = bool(raw_econ.get("contracts_enabled", true))
	var hide_contract_offers: bool = bool(raw_econ.get("hide_contract_offers", false))

	# Determine v2 ledger vs v1 migration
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
		# Preserve Milestone 4 CurrencyLedger 4-bucket & peak Scrap production metadata
		if raw_ledger.has("best_scrap_per_sec"):
			clean_ledger["best_scrap_per_sec"] = _sanitize_non_neg_float(raw_ledger["best_scrap_per_sec"], 0.0)
		for bk: String in LEDGER_BUCKET_KEYS:
			if raw_ledger.has(bk) and raw_ledger[bk] is Dictionary:
				clean_ledger[bk] = _sanitize_float_map(raw_ledger[bk] as Dictionary)
	else:
		# Seamless v1 -> v2 migration constructing full 5-currency CurrencyLedger state
		var v1_scrap: float = _sanitize_non_neg_float(raw_econ.get("scrap", 0.0), 0.0)
		var v1_run_scrap: float = _sanitize_non_neg_float(raw_econ.get("run_scrap", v1_scrap), 0.0)
		var v1_life_scrap: float = maxf(v1_scrap, _sanitize_non_neg_float(raw_econ.get("lifetime_scrap", v1_scrap), 0.0))
		var v1_ema: float = _sanitize_non_neg_float(raw_econ.get("ema_scrap_per_sec", 0.0), 0.0)
		var v1_shards: int = _sanitize_int(raw_econ.get("core_shards", 0), 0, 1000000000, 0)
		var v1_permits: int = _sanitize_int(raw_econ.get("demolition_permits", 0), 0, 1000000000, 0)
		var v1_total_permits: int = maxi(
			v1_permits,
			_sanitize_int(raw_econ.get("total_permits_earned", v1_permits), 0, 1000000000, v1_permits)
		)

		var shards_unlocked: bool = (v1_shards > 0 or highest_stage_cleared >= 1)
		var essence_unlocked: bool = (highest_stage_cleared >= 2)
		var essence_discovered: bool = (highest_stage_cleared >= 1)
		var permits_unlocked: bool = (v1_permits > 0 or total_ascensions > 0)
		var permits_discovered: bool = (permits_unlocked or v1_life_scrap >= 10000000.0)
		var relics_discovered: bool = (total_ascensions >= 1)

		clean_ledger["scrap"] = {
			"current": v1_scrap,
			"run_earned": v1_run_scrap,
			"lifetime_earned": v1_life_scrap,
			"peak_balance": v1_life_scrap,
			"unlocked": true,
			"discovered": true,
			"ema_rate": v1_ema,
			"peak_rate": v1_ema,
			"source_breakdown": {},
		}
		clean_ledger["shards"] = {
			"current": float(v1_shards),
			"run_earned": float(v1_shards),
			"lifetime_earned": float(v1_shards),
			"peak_balance": float(v1_shards),
			"unlocked": shards_unlocked,
			"discovered": shards_unlocked,
			"ema_rate": 0.0,
			"peak_rate": 0.0,
			"source_breakdown": {},
		}
		clean_ledger["essence"] = {
			"current": 0.0,
			"run_earned": 0.0,
			"lifetime_earned": 0.0,
			"peak_balance": 0.0,
			"unlocked": essence_unlocked,
			"discovered": essence_discovered,
			"ema_rate": 0.0,
			"peak_rate": 0.0,
			"source_breakdown": {},
		}
		clean_ledger["permits"] = {
			"current": float(v1_permits),
			"run_earned": 0.0,
			"lifetime_earned": float(v1_total_permits),
			"peak_balance": float(v1_total_permits),
			"unlocked": permits_unlocked,
			"discovered": permits_discovered,
			"ema_rate": 0.0,
			"peak_rate": 0.0,
			"source_breakdown": {},
		}
		clean_ledger["relics"] = {
			"current": 0.0,
			"run_earned": 0.0,
			"lifetime_earned": 0.0,
			"peak_balance": 0.0,
			"unlocked": false,
			"discovered": relics_discovered,
			"ema_rate": 0.0,
			"peak_rate": 0.0,
			"source_breakdown": {},
		}

	var scrap_acct: Dictionary = clean_ledger["scrap"] as Dictionary
	var shards_acct: Dictionary = clean_ledger["shards"] as Dictionary
	var permits_acct: Dictionary = clean_ledger["permits"] as Dictionary

	var clean_scrap: float = float(scrap_acct["current"])
	var clean_run_scrap: float = float(scrap_acct["run_earned"])
	var clean_life_scrap: float = maxf(
		float(scrap_acct["lifetime_earned"]),
		_sanitize_non_neg_float(raw_econ.get("lifetime_scrap", 0.0), 0.0)
	)
	scrap_acct["lifetime_earned"] = clean_life_scrap
	scrap_acct["peak_balance"] = maxf(float(scrap_acct["peak_balance"]), clean_scrap)

	var clean_ema: float = float(scrap_acct["ema_rate"])
	var clean_shards: int = int(shards_acct["current"])
	var clean_permits: int = int(permits_acct["current"])
	var clean_total_permits: int = maxi(
		clean_permits,
		_sanitize_int(raw_econ.get("total_permits_earned", clean_permits), 0, 1000000000, clean_permits)
	)
	permits_acct["lifetime_earned"] = maxf(float(permits_acct["lifetime_earned"]), float(clean_total_permits))

	# Sanitize stage clear maps
	var clean_first_clear: Dictionary = _sanitize_stage_flag_dict(
		raw_econ.get("first_clear_stages", src.get("first_clear_stages", {}))
	)
	var clean_first_post_asc: Dictionary = _sanitize_stage_flag_dict(
		raw_econ.get("first_post_asc_stages", {})
	)

	# Sanitize refinery counts
	var clean_refinery: Dictionary = _sanitize_count_dict(
		raw_econ.get("refinery_counts", src.get("refinery_counts", {})),
		1000000000
	)

	# Sanitize upgrade levels (clamping negatives/NaN/Inf and respecting catalog max_level)
	var clean_levels: Dictionary = {}
	var raw_levels_v: Variant = raw_econ.get("levels", {})
	if raw_levels_v is Dictionary:
		for k: Variant in (raw_levels_v as Dictionary).keys():
			var ks: String = str(k).strip_edges()
			if ks.is_empty():
				continue
			var entry: Dictionary = EconomyCatalogScript.get_entry(ks)
			var max_lv: int = int(entry.get("max_level", 0)) if not entry.is_empty() else 0
			var cap: int = max_lv if max_lv > 0 else MAX_UPGRADE_LEVEL_FALLBACK
			var lv: int = _sanitize_int((raw_levels_v as Dictionary)[k], 0, cap, 0)
			if lv > 0:
				clean_levels[ks] = lv

	# Sanitize Milestone 4 optional analytics, cosmetics & settings (100% backward-compatible)
	var clean_stage_records: Dictionary = _sanitize_stage_records(
		raw_econ.get("stage_records", src.get("stage_records", {}))
	)
	var clean_avg_clear_sec: float = _sanitize_non_neg_float(
		raw_econ.get("avg_clear_sec", src.get("avg_clear_sec", 0.0)),
		0.0,
		MAX_CLEAR_SEC
	)
	var clean_total_clears_timed: int = _sanitize_int(
		raw_econ.get("total_clears_timed", src.get("total_clears_timed", 0)),
		0,
		1000000000,
		0
	)
	var clean_best_scrap_per_sec: float = maxf(
		float(scrap_acct.get("peak_rate", 0.0)),
		maxf(
			_sanitize_non_neg_float(raw_econ.get("best_scrap_per_sec", src.get("best_scrap_per_sec", 0.0)), 0.0),
			_sanitize_non_neg_float(clean_ledger.get("best_scrap_per_sec", 0.0), 0.0)
		)
	)
	clean_ledger["best_scrap_per_sec"] = clean_best_scrap_per_sec
	var clean_cosmetic_trail_id: String = _sanitize_cosmetic_trail_id(
		raw_econ.get("cosmetic_trail_id", src.get("cosmetic_trail_id", "default"))
	)
	var clean_unlocked_trails: Array[String] = _sanitize_unlocked_trails(
		raw_econ.get("unlocked_trails", src.get("unlocked_trails", [])),
		clean_cosmetic_trail_id
	)
	var clean_m4_settings: Dictionary = _sanitize_m4_settings(
		src.get("settings", raw_econ.get("settings", {}))
	)
	# Sanitize Milestone 5 projectile evolutions (100% backward-compatible with pre-M5 saves)
	var clean_evolutions_unlocked: Array[String] = _sanitize_evolutions_unlocked(
		raw_econ.get("evolutions_unlocked", src.get("evolutions_unlocked", []))
	)
	var clean_active_evolutions: Dictionary = _sanitize_active_evolutions(
		raw_econ.get("active_evolutions", src.get("active_evolutions", {})),
		clean_evolutions_unlocked
	)
	# Sanitize Milestone 6 boss megastructures (100% backward-compatible with pre-M6 saves)
	var clean_bosses_defeated: Array[String] = _sanitize_bosses_defeated(
		raw_econ.get("bosses_defeated", src.get("bosses_defeated", []))
	)
	var clean_boss_records: Dictionary = _sanitize_boss_records(
		raw_econ.get("boss_records", src.get("boss_records", {}))
	)
	# Sanitize Milestone 7 Prestige Skill Tree & Programmable Foreman (100% backward-compatible)
	var clean_prestige_ranks: Dictionary = _sanitize_prestige_ranks(
		raw_econ.get("prestige_ranks", src.get("prestige_ranks", {}))
	)
	var clean_foreman_config: Dictionary = _sanitize_foreman_config(
		raw_econ.get("foreman_config", src.get("foreman_config", {}))
	)
	# Sanitize Milestone 8 Equipment & Collection Museum (100% backward-compatible)
	var clean_equipment_owned: Array[String] = _sanitize_equipment_owned(
		raw_econ.get("equipment_owned", src.get("equipment_owned", []))
	)
	var clean_equipped_gear: Dictionary = _sanitize_equipped_gear(
		raw_econ.get("equipped_gear", src.get("equipped_gear", {})),
		clean_equipment_owned
	)
	var clean_collection: Dictionary = _sanitize_collection_dict(
		raw_econ.get("collection", src.get("collection", {}))
	)

	var clean_econ: Dictionary = {
		"version": 3,
		"ledger": clean_ledger,
		"scrap": clean_scrap,
		"lifetime_scrap": clean_life_scrap,
		"run_scrap": clean_run_scrap,
		"core_shards": clean_shards,
		"demolition_permits": clean_permits,
		"total_permits_earned": clean_total_permits,
		"total_ascensions": total_ascensions,
		"highest_stage_cleared": highest_stage_cleared,
		"highest_post_asc_stage": highest_post_asc_stage,
		"first_clear_stages": clean_first_clear,
		"first_post_asc_stages": clean_first_post_asc,
		"refinery_counts": clean_refinery,
		"total_refinery_transmutes": total_refinery_transmutes,
		"plot_tier_unlocked": plot_tier_unlocked,
		"farm_current_tier": farm_current_tier,
		"auto_advance_enabled": auto_advance_enabled,
		"contracts_enabled": contracts_enabled,
		"hide_contract_offers": hide_contract_offers,
		"ema_scrap_per_sec": clean_ema,
		"stage_records": clean_stage_records,
		"avg_clear_sec": clean_avg_clear_sec,
		"total_clears_timed": clean_total_clears_timed,
		"best_scrap_per_sec": clean_best_scrap_per_sec,
		"cosmetic_trail_id": clean_cosmetic_trail_id,
		"unlocked_trails": clean_unlocked_trails,
		"evolutions_unlocked": clean_evolutions_unlocked,
		"active_evolutions": clean_active_evolutions,
		"bosses_defeated": clean_bosses_defeated,
		"boss_records": clean_boss_records,
		"prestige_ranks": clean_prestige_ranks,
		"foreman_config": clean_foreman_config,
		"equipment_owned": clean_equipment_owned,
		"equipped_gear": clean_equipped_gear,
		"collection": clean_collection,
		"levels": clean_levels,
	}

	var clean_payload: Dictionary = {
		"schema": SAVE_SCHEMA_VERSION,
		"saved_unix": saved_unix,
		"stage_number": stage_number,
		"material_tier": material_tier,
		"high_score": high_score,
		"highest_stage_cleared": highest_stage_cleared,
		"highest_post_asc_stage": highest_post_asc_stage,
		"first_clear_stages": clean_first_clear.duplicate(true),
		"refinery_counts": clean_refinery.duplicate(true),
		"ledger": clean_ledger.duplicate(true),
		"stage_records": clean_stage_records.duplicate(true),
		"avg_clear_sec": clean_avg_clear_sec,
		"total_clears_timed": clean_total_clears_timed,
		"best_scrap_per_sec": clean_best_scrap_per_sec,
		"cosmetic_trail_id": clean_cosmetic_trail_id,
		"unlocked_trails": clean_unlocked_trails.duplicate(),
		"evolutions_unlocked": clean_evolutions_unlocked.duplicate(),
		"active_evolutions": clean_active_evolutions.duplicate(true),
		"bosses_defeated": clean_bosses_defeated.duplicate(),
		"boss_records": clean_boss_records.duplicate(true),
		"prestige_ranks": clean_prestige_ranks.duplicate(true),
		"foreman_config": clean_foreman_config.duplicate(true),
		"equipment_owned": clean_equipment_owned.duplicate(),
		"equipped_gear": clean_equipped_gear.duplicate(true),
		"collection": clean_collection.duplicate(true),
		"settings": clean_m4_settings,
		"economy": clean_econ,
	}
	if src.has("contracts") and src["contracts"] is Dictionary:
		clean_payload["contracts"] = _sanitize_contracts_dict(src["contracts"] as Dictionary)
	if src.has("daily_records") and src["daily_records"] is Dictionary:
		clean_payload["daily_records"] = _sanitize_daily_records(src["daily_records"] as Dictionary)

	return {
		"payload": clean_payload,
		"migrated_from_v1": migrated_from_v1,
	}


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
		var sc: int = _sanitize_int(d.get("score", 0), 0, 2000000000, 0)
		var ms: int = _sanitize_int(d.get("clear_ms", 0), 0, 86400000, 0)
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
		var st: int = _sanitize_int(k, 0, 1000000, -1)
		if st < 0:
			continue
		var entry_v: Variant = (val as Dictionary)[k]
		if entry_v is Dictionary:
			var ed: Dictionary = entry_v as Dictionary
			var best_s: float = _sanitize_non_neg_float(ed.get("best_sec", 0.0), 0.0, MAX_CLEAR_SEC)
			var last_s: float = _sanitize_non_neg_float(ed.get("last_sec", best_s), 0.0, MAX_CLEAR_SEC)
			var clears: int = _sanitize_int(ed.get("clears", 1 if best_s > 0.0 else 0), 0, 1000000000, 0)
			if best_s > 0.0 or clears > 0:
				out[str(st)] = {
					"best_sec": best_s,
					"last_sec": last_s,
					"clears": clears,
				}
		else:
			var sec: float = _sanitize_non_neg_float(entry_v, 0.0, MAX_CLEAR_SEC)
			if sec > 0.0:
				out[str(st)] = sec
	return out


static func _sanitize_cosmetic_trail_id(val: Variant) -> String:
	if val == null:
		return "default"
	var tid: String = str(val).strip_edges().to_lower()
	if VALID_COSMETIC_TRAILS.has(tid):
		return tid
	return "default"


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
		var elem_id: int = _sanitize_int(k, 0, 4, -1)
		if elem_id < 0 or elem_id > 4:
			continue
		var raw_id: Variant = (val as Dictionary)[k]
		if raw_id == null:
			continue
		var eid: String = str(raw_id).strip_edges().to_lower()
		if not EVOLUTION_ID_ELEMENTS.has(eid):
			continue
		if int(EVOLUTION_ID_ELEMENTS[eid]) != elem_id:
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
		var best_s: float = _sanitize_non_neg_float(ed.get("best_sec", 0.0), 0.0, MAX_CLEAR_SEC)
		var defs: int = _sanitize_int(ed.get("defeats", 0), 0, 1000000000, 0)
		if best_s > 0.0 or defs > 0:
			out[bid] = {
				"best_sec": best_s,
				"defeats": defs,
			}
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
		var rk: int = _sanitize_int((val as Dictionary)[k], 0, max_rk, 0)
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

	var reserve: float = 0.20
	var res_raw: Variant = src.get("min_reserve_pct", 0.20)
	if res_raw is float or res_raw is int:
		var rf: float = float(res_raw)
		reserve = 0.20 if (is_nan(rf) or is_inf(rf)) else clampf(rf, 0.0, 0.80)
	elif res_raw is String:
		var rs: String = (res_raw as String).strip_edges().to_lower()
		if rs.is_valid_float() and rs != "nan" and rs != "inf" and rs != "-inf":
			var rsf: float = rs.to_float()
			reserve = 0.20 if (is_nan(rsf) or is_inf(rsf)) else clampf(rsf, 0.0, 0.80)

	var thresh: float = 500000.0
	var th_raw: Variant = src.get("refinery_scrap_threshold", 500000.0)
	if th_raw is float or th_raw is int:
		var tf: float = float(th_raw)
		thresh = 500000.0 if (is_nan(tf) or is_inf(tf)) else clampf(tf, 1000.0, MAX_CURRENCY_VALUE)
	elif th_raw is String:
		var ts: String = (th_raw as String).strip_edges().to_lower()
		if ts.is_valid_float() and ts != "nan" and ts != "inf" and ts != "-inf":
			var tsf: float = ts.to_float()
			thresh = 500000.0 if (is_nan(tsf) or is_inf(tsf)) else clampf(tsf, 1000.0, MAX_CURRENCY_VALUE)

	return {
		"enabled": bool(src.get("enabled", false)),
		"priority": prio,
		"min_reserve_pct": reserve,
		"buy_milestones_only": bool(src.get("buy_milestones_only", false)),
		"preferred_crew": crew,
		"auto_stage_advance": bool(src.get("auto_stage_advance", true)),
		"auto_refinery_enabled": bool(src.get("auto_refinery_enabled", false)),
		"refinery_scrap_threshold": thresh,
	}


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
		if not EQUIPMENT_ITEM_SLOTS.has(iid):
			continue
		if str(EQUIPMENT_ITEM_SLOTS[iid]) != slot:
			continue
		if not owned_set.has(iid):
			continue
		out[slot] = iid
	return out


static func _sanitize_collection_dict(val: Variant) -> Dictionary:
	var src: Dictionary = (val as Dictionary) if val is Dictionary else {}
	var clean_reactions: Array[String] = []
	var seen_r: Dictionary = {}
	var raw_r: Variant = src.get("reactions_discovered", [])
	if raw_r is Array:
		for item: Variant in (raw_r as Array):
			if clean_reactions.size() >= 64 or item == null:
				continue
			var rs: String = str(item).strip_edges().left(64)
			if not rs.is_empty() and not seen_r.has(rs):
				seen_r[rs] = true
				clean_reactions.append(rs)
	elif raw_r is Dictionary:
		for k: Variant in (raw_r as Dictionary).keys():
			if clean_reactions.size() >= 64 or not bool((raw_r as Dictionary)[k]):
				continue
			var rs: String = str(k).strip_edges().left(64)
			if not rs.is_empty() and not seen_r.has(rs):
				seen_r[rs] = true
				clean_reactions.append(rs)

	var clean_mats: Array = []
	var seen_m: Dictionary = {}
	var raw_m: Variant = src.get("materials_discovered", [])
	if raw_m is Array:
		for item: Variant in (raw_m as Array):
			if clean_mats.size() >= 64 or item == null:
				continue
			if item is int or item is float:
				var mf: float = float(item)
				if is_nan(mf) or is_inf(mf) or mf < 0.0 or mf > 255.0:
					continue
				var mi: int = int(floor(mf))
				var mk: String = "i:%d" % mi
				if not seen_m.has(mk):
					seen_m[mk] = true
					clean_mats.append(mi)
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
					if not seen_m.has(mk2):
						seen_m[mk2] = true
						clean_mats.append(msi)
				else:
					var mk3: String = "s:%s" % ms
					if not seen_m.has(mk3):
						seen_m[mk3] = true
						clean_mats.append(ms)

	return {
		"reactions_discovered": clean_reactions,
		"materials_discovered": clean_mats,
		"lifetime_voxels_destroyed": _sanitize_int(src.get("lifetime_voxels_destroyed", 0), 0, 9007199254740991, 0),
		"largest_collapse_voxels": _sanitize_int(src.get("largest_collapse_voxels", 0), 0, 1000000000, 0),
		"highest_combo": _sanitize_int(src.get("highest_combo", 0), 0, 1000000000, 0),
	}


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
			density = _sanitize_int(ds, 0, 2, 1)
	else:
		density = _sanitize_int(density_raw, 0, 2, 1)

	var shake_raw: Variant = src.get("camera_shake_scale", 1.0)
	var shake: float = 1.0
	if shake_raw is float or shake_raw is int:
		var sf: float = float(shake_raw)
		shake = 1.0 if (is_nan(sf) or is_inf(sf)) else clampf(sf, 0.0, 1.0)
	elif shake_raw is String:
		var ss: String = (shake_raw as String).strip_edges().to_lower()
		if ss.is_valid_float() and ss != "nan" and ss != "inf" and ss != "-inf":
			var ssf: float = ss.to_float()
			shake = 1.0 if (is_nan(ssf) or is_inf(ssf)) else clampf(ssf, 0.0, 1.0)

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
		out[ks] = _sanitize_non_neg_float(d[k], 0.0)
	return out


static func _sanitize_contracts_dict(raw_c: Dictionary) -> Dictionary:
	# Mirrors ContractState.serialize() lossless schema while sanitizing all fields.
	# Unfinished active objectives are never persisted and are cancelled on reload by ContractState.deserialize().
	var out: Dictionary = {
		"contracts_enabled": bool(raw_c.get("contracts_enabled", true)),
		"hide_contract_offers": bool(raw_c.get("hide_contract_offers", false)),
		"attempt_seq": _sanitize_int(raw_c.get("attempt_seq", 0), 0, 1000000000, 0),
		"turret_contract_ever_offered": bool(raw_c.get("turret_contract_ever_offered", false)),
		"lifetime_completed": _sanitize_int(raw_c.get("lifetime_completed", 0), 0, 1000000000, 0),
		"lifetime_bonus_scrap": _sanitize_non_neg_float(raw_c.get("lifetime_bonus_scrap", 0.0), 0.0),
		"completed_by_id": _sanitize_count_dict(raw_c.get("completed_by_id", {}), 1000000000),
		"last_settled_attempt_id": str(raw_c.get("last_settled_attempt_id", "")).strip_edges().left(64),
		"last_settled_contract_id": str(raw_c.get("last_settled_contract_id", "")).strip_edges().left(64),
		"last_settled_bonus_scrap": _sanitize_non_neg_float(raw_c.get("last_settled_bonus_scrap", 0.0), 0.0),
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
	var cur: float = _sanitize_non_neg_float(raw_acct.get("current", 0.0), 0.0)
	if is_int_cur:
		cur = floor(cur + 0.0001)
	var run_e: float = _sanitize_non_neg_float(raw_acct.get("run_earned", cur), 0.0)
	if is_int_cur:
		run_e = floor(run_e + 0.0001)
	var life_e: float = maxf(cur, _sanitize_non_neg_float(raw_acct.get("lifetime_earned", cur), 0.0))
	if is_int_cur:
		life_e = floor(life_e + 0.0001)
	var peak_b: float = maxf(cur, _sanitize_non_neg_float(raw_acct.get("peak_balance", cur), 0.0))
	if is_int_cur:
		peak_b = floor(peak_b + 0.0001)
	var ema_r: float = _sanitize_non_neg_float(raw_acct.get("ema_rate", 0.0), 0.0)
	var peak_r: float = maxf(ema_r, _sanitize_non_neg_float(raw_acct.get("peak_rate", ema_r), 0.0))
	var unlocked: bool = true if cur_id == "scrap" else (bool(raw_acct.get("unlocked", false)) or cur > 0.0 or life_e > 0.0)
	var discovered: bool = unlocked or bool(raw_acct.get("discovered", false))

	var clean_sb: Dictionary = {}
	var sb_v: Variant = raw_acct.get("source_breakdown", {})
	if sb_v is Dictionary:
		for k: Variant in (sb_v as Dictionary).keys():
			var ks: String = str(k).strip_edges()
			if ks.is_empty():
				continue
			var sv: float = _sanitize_non_neg_float((sb_v as Dictionary)[k], 0.0)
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


static func _sanitize_stage_flag_dict(val: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (val is Dictionary):
		return out
	for k: Variant in (val as Dictionary).keys():
		if not bool((val as Dictionary)[k]):
			continue
		var st: int = _sanitize_int(k, 0, 1000000, -1)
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
		var c: int = _sanitize_int((val as Dictionary)[k], 0, max_count, 0)
		if c > 0:
			out[ks] = c
	return out


static func _sanitize_non_neg_float(val: Variant, default_val: float = 0.0, max_val: float = MAX_CURRENCY_VALUE) -> float:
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


static func _sanitize_int(val: Variant, min_val: int, max_val: int, default_val: int) -> int:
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


static func _canonicalize_for_hash(v: Variant) -> Variant:
	# Normalizes int -> float and Dictionary keys -> String so JSON.stringify(..., "", true)
	# produces byte-identical output before saving and after JSON.parse().
	if v is Dictionary:
		var d: Dictionary = v as Dictionary
		var out: Dictionary = {}
		var keys_str: Array[String] = []
		var key_map: Dictionary = {}
		for k: Variant in d.keys():
			var ks: String = str(k)
			keys_str.append(ks)
			key_map[ks] = k
		keys_str.sort()
		for ks: String in keys_str:
			out[ks] = _canonicalize_for_hash(d[key_map[ks]])
		return out
	if v is Array:
		var arr: Array = v as Array
		var out_arr: Array = []
		out_arr.resize(arr.size())
		for i: int in range(arr.size()):
			out_arr[i] = _canonicalize_for_hash(arr[i])
		return out_arr
	if v is int:
		return float(v)
	if v is float:
		var f: float = v as float
		if is_nan(f) or is_inf(f):
			return 0.0
		return f
	return v


static func _strip_whitespace(text: String) -> String:
	var out: String = text.replace(" ", "").replace("\n", "").replace("\r", "").replace("\t", "")
	return out


static func _is_valid_base64(b64: String) -> bool:
	var n: int = b64.length()
	if n == 0 or (n % 4) != 0:
		return false
	var pad_seen: bool = false
	for i: int in range(n):
		var c: int = b64.unicode_at(i)
		if c == 61: # '='
			if i < n - 2:
				return false
			pad_seen = true
			continue
		if pad_seen:
			return false
		var is_upper: bool = (c >= 65 and c <= 90)
		var is_lower: bool = (c >= 97 and c <= 122)
		var is_digit: bool = (c >= 48 and c <= 57)
		var is_sym: bool = (c == 43 or c == 47) # '+' or '/'
		if not (is_upper or is_lower or is_digit or is_sym):
			return false
	return true


static func _is_valid_sha256_hex(hex_str: String) -> bool:
	if hex_str.length() != 64:
		return false
	for i: int in range(64):
		var c: int = hex_str.unicode_at(i)
		var is_digit: bool = (c >= 48 and c <= 57) # '0'..'9'
		var is_lower: bool = (c >= 97 and c <= 102) # 'a'..'f'
		var is_upper: bool = (c >= 65 and c <= 70) # 'A'..'F'
		if not (is_digit or is_lower or is_upper):
			return false
	return true


static func _read_file_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text: String = f.get_as_text()
	f.close()
	return text


static func _remove_file_if_exists(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
