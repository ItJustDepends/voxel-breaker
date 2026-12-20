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

const CURRENCY_IDS: PackedStringArray = ["scrap", "shards", "essence", "permits", "relics"]
const INTEGER_CURRENCIES: PackedStringArray = ["shards", "permits", "relics"]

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
	if sim == null:
		return false
	var econ: Variant = sim.get("economy")
	if econ == null or not econ.has_method("to_dict"):
		return false

	var saved_at_unix: int = int(Time.get_unix_time_from_system())
	var econ_dict: Dictionary = econ.call("to_dict")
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
		var c_obj: Variant = sim.get("contracts")
		if c_obj != null and c_obj.has_method("serialize"):
			var c_data: Variant = c_obj.call("serialize")
			if c_data is Dictionary:
				raw_payload["contracts"] = c_data

	var validated: Dictionary = _validate_and_sanitize_payload(raw_payload)
	if validated.is_empty():
		return false
	var clean_payload: Dictionary = validated["payload"]
	var envelope: Dictionary = wrap_envelope(clean_payload, saved_at_unix)
	var expected_sha: String = str(envelope["sha256"])
	var envelope_text: String = JSON.stringify(envelope, "", true)

	var ok: bool = _write_local_atomic_with_backups(envelope_text, expected_sha, get_active_save_path())
	if ok and steam_bridge != null and steam_bridge.has_method("save_cloud_json"):
		# SteamBridge persists strictly to Steam Remote Storage (never local disk)
		steam_bridge.call("save_cloud_json", SAVE_FILENAME, envelope_text)
	return ok


static func load_game(sim: Object, steam_bridge: Node = null) -> Dictionary:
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
	var econ: Variant = sim.get("economy")
	if econ == null or not econ.has_method("from_dict"):
		return empty_result

	# 1. Load local save independently (with automatic primary -> .bak1 -> .bak2 -> .bak3 recovery)
	var local_candidate: Dictionary = _load_local_with_recovery(get_active_save_path())

	# 2. Load Steam Cloud save independently (verified integrity envelope required)
	var cloud_candidate: Dictionary = {}
	if steam_bridge != null and steam_bridge.has_method("load_cloud_json"):
		var cloud_text: String = str(steam_bridge.call("load_cloud_json", SAVE_FILENAME))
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

	econ.call("from_dict", econ_dict)
	if "contracts" in sim:
		var c_obj: Variant = sim.get("contracts")
		if c_obj != null:
			if best_dict.has("contracts") and best_dict["contracts"] is Dictionary and c_obj.has_method("deserialize"):
				c_obj.call("deserialize", (best_dict["contracts"] as Dictionary).duplicate(true))
			if c_obj.has_method("configure_flags"):
				c_obj.call("configure_flags", bool(econ.get("contracts_enabled")), bool(econ.get("hide_contract_offers")))
	if "stage_number" in sim:
		sim.set("stage_number", maxi(1, int(best_dict.get("stage_number", 1))))
	if "material_tier" in sim:
		sim.set("material_tier", maxi(1, int(best_dict.get("material_tier", 1))))
	if "high_score" in sim:
		sim.set("high_score", maxi(int(sim.get("high_score")), int(best_dict.get("high_score", 0))))

	var saved_unix: float = float(chosen.get("saved_at_unix", 0))
	if saved_unix <= 0.0:
		saved_unix = float(best_dict.get("saved_unix", 0.0))
	var now_unix: float = Time.get_unix_time_from_system()
	var max_hours: float = clampf(float(econ.get("cached_offline_hours")), 0.0, 24.0)
	var eff: float = clampf(float(econ.get("cached_offline_eff")), 0.0, 1.0)
	var saved_rate: float = _sanitize_non_neg_float(econ.get("ema_scrap_per_sec"), 0.0)

	# Guard strictly against backward clock skew or missing timestamps
	var elapsed: float = 0.0
	if saved_unix > 1000000.0 and now_unix > saved_unix:
		elapsed = clampf(now_unix - saved_unix, 0.0, max_hours * 3600.0)

	var offline_scrap: float = 0.0
	if elapsed >= MIN_OFFLINE_PAYOUT_SEC and saved_rate > 0.05:
		offline_scrap = elapsed * saved_rate * eff
		if is_nan(offline_scrap) or is_inf(offline_scrap) or offline_scrap < 0.0:
			offline_scrap = 0.0
		elif econ.has_method("add_offline_scrap"):
			econ.call("add_offline_scrap", offline_scrap)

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
	}


static func reset_save(steam_bridge: Node = null) -> void:
	var base_path: String = get_active_save_path()
	_remove_file_if_exists(base_path)
	_remove_file_if_exists(get_tmp_path(base_path))
	for slot: int in range(1, MAX_BACKUPS + 1):
		_remove_file_if_exists(get_backup_path(slot, base_path))
	if steam_bridge != null and steam_bridge.has_method("save_cloud_json"):
		steam_bridge.call("save_cloud_json", SAVE_FILENAME, "")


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
		"economy": clean_econ,
	}
	if src.has("contracts") and src["contracts"] is Dictionary:
		clean_payload["contracts"] = _sanitize_contracts_dict(src["contracts"] as Dictionary)

	return {
		"payload": clean_payload,
		"migrated_from_v1": migrated_from_v1,
	}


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
