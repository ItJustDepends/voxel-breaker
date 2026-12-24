class_name SaveManager
extends RefCounted

## Hardened Atomic JSON Persistence (schema = 2 with seamless v1 -> v2 migration):
## - Integrity Envelope + SHA-256 Checksum verified via String.sha256_text()
## - Rotating Atomic Backups (primary + .bak1, .bak2, .bak3) with write -> flush -> read-back verify -> rotate -> atomic rename
## - Strict Schema Validation & Sanitization delegated cleanly to SaveSanitizer
## - Automatic Corruption Recovery walking primary -> .bak1 -> .bak2 -> .bak3
## - Independent Steam Cloud Conflict Resolution (strictly higher progression: total_ascensions -> lifetime_scrap -> saved_at_unix)
## - Portable SHA-256-signed Save Export/Import ("VS1:<base64>")
## - Clock-skew-safe Offline Idle Progress payout.

const SaveSanitizerScript := preload("res://scripts/incremental/save_sanitizer.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const GameSimScript := preload("res://scripts/sim/game_sim.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")

const ENVELOPE_VERSION: int = 1
const SAVE_SCHEMA_VERSION: int = SaveSanitizerScript.SAVE_SCHEMA_VERSION
const MAX_BACKUPS: int = 3
const MAX_UNIX_TIMESTAMP: float = SaveSanitizerScript.MAX_UNIX_TIMESTAMP
const SAVE_FILENAME := "incremental_save.json"
const LOCAL_SAVE_PATH := "user://incremental_save.json"
const LOCAL_TMP_PATH := "user://incremental_save.json.tmp"
const MIN_OFFLINE_PAYOUT_SEC: float = 30.0
const EXPORT_PREFIX := "VS1:"
const MAX_IMPORT_STRING_BYTES: int = 2097152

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
	# Defense-in-depth: NEVER overwrite Career save on disk or Steam Cloud during any
	# temporary mode (Daily Challenge, Replay Playback, Custom .vox, Trial, Sandbox, Editor).
	var gsim: GameSimScript = sim as GameSimScript
	if gsim != null and gsim.is_temporary_mode_active():
		return false

	var saved_at_unix: int = int(Time.get_unix_time_from_system())
	var raw_payload: Dictionary = _build_raw_payload_from_sim(sim, saved_at_unix)
	if raw_payload.is_empty():
		return false

	var validated: Dictionary = SaveSanitizerScript.validate_and_sanitize_payload(raw_payload)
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
			raw_payload["contracts"] = c_obj.serialize()

	# Mirror optional M4-M8 fields from econ_dict or sim if present
	for k: String in [
		"stage_records", "avg_clear_sec", "total_clears_timed", "best_scrap_per_sec",
		"cosmetic_trail_id", "unlocked_trails", "evolutions_unlocked", "active_evolutions",
		"bosses_defeated", "boss_records", "prestige_ranks", "foreman_config",
		"equipment_owned", "equipped_gear", "collection",
		"characters_unlocked", "active_character_id", "trials_completed",
	]:
		if econ_dict.has(k):
			raw_payload[k] = econ_dict[k]
		elif k in sim:
			raw_payload[k] = sim.get(k)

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
	_apply_restored_sim_fields(sim, econ, best_dict)

	var saved_unix: float = float(chosen.get("saved_at_unix", 0))
	if saved_unix <= 0.0:
		saved_unix = float(best_dict.get("saved_unix", 0.0))
	var now_unix: float = Time.get_unix_time_from_system()
	var max_hours: float = clampf(econ.cached_offline_hours, 0.0, 24.0)
	var eff: float = clampf(econ.cached_offline_eff, 0.0, 1.0)
	var saved_rate: float = SaveSanitizerScript.sanitize_non_neg_float(econ.ema_scrap_per_sec, 0.0)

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


static func _apply_restored_sim_fields(sim: Object, econ: EconomyStateScript, best_dict: Dictionary) -> void:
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


static func export_save_string(payload: Dictionary) -> String:
	## Produces a portable, clipboard-safe SHA-256-signed save string ("VS1:<base64>").
	## Accepts either a raw save payload Dictionary or a pre-wrapped envelope Dictionary.
	if payload.is_empty():
		return ""

	var raw_inner: Variant = payload
	var explicit_ts: int = -1
	if payload.has("envelope_version") and payload.has("payload") and payload["payload"] is Dictionary:
		raw_inner = payload["payload"]
		explicit_ts = SaveSanitizerScript.sanitize_int(payload.get("saved_at_unix", -1), -1, int(MAX_UNIX_TIMESTAMP), -1)

	var validated: Dictionary = SaveSanitizerScript.validate_and_sanitize_payload(raw_inner)
	if validated.is_empty():
		return ""

	var clean_payload: Dictionary = validated["payload"] as Dictionary
	if explicit_ts <= 0:
		explicit_ts = SaveSanitizerScript.sanitize_int(clean_payload.get("saved_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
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
		var b64_clean: String = _strip_whitespace(trimmed.substr(EXPORT_PREFIX.length()))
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
		var existing_ts: int = SaveSanitizerScript.sanitize_int(payload_copy.get("saved_unix", ts), 0, int(MAX_UNIX_TIMESTAMP), ts)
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
	if parser.parse(json_text) != OK:
		invalid["reason"] = "json_parse_error"
		return invalid

	var parsed: Variant = parser.data
	if not (parsed is Dictionary):
		invalid["reason"] = "root_not_dict"
		return invalid
	var root: Dictionary = parsed as Dictionary

	if root.has("envelope_version") or root.has("sha256") or root.has("payload"):
		return _verify_signed_envelope(root, invalid)

	# Legacy un-enveloped save fallback (for pre-hardening local v1/v2 saves)
	if not allow_legacy_unenveloped:
		invalid["reason"] = "missing_envelope"
		return invalid

	var legacy_validated: Dictionary = SaveSanitizerScript.validate_and_sanitize_payload(root)
	if legacy_validated.is_empty():
		invalid["reason"] = "legacy_schema_invalid"
		return invalid

	var legacy_payload: Dictionary = legacy_validated["payload"] as Dictionary
	var legacy_ts: int = SaveSanitizerScript.sanitize_int(legacy_payload.get("saved_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
	return {
		"valid": true,
		"reason": "ok_legacy",
		"payload": legacy_payload,
		"saved_at_unix": legacy_ts,
		"migrated_from_v1": bool(legacy_validated.get("migrated_from_v1", false)),
		"enveloped": false,
	}


static func _verify_signed_envelope(root: Dictionary, invalid: Dictionary) -> Dictionary:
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

	var validated: Dictionary = SaveSanitizerScript.validate_and_sanitize_payload(payload_v)
	if validated.is_empty():
		invalid["reason"] = "schema_validation_failed"
		return invalid

	var clean_payload: Dictionary = validated["payload"] as Dictionary
	var env_ts: int = SaveSanitizerScript.sanitize_int(root.get("saved_at_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
	var payload_ts: int = SaveSanitizerScript.sanitize_int(clean_payload.get("saved_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
	if env_ts > 0 and payload_ts > 0 and absi(env_ts - payload_ts) > 2:
		invalid["reason"] = "timestamp_mismatch"
		return invalid

	return {
		"valid": true,
		"reason": "ok",
		"payload": clean_payload,
		"saved_at_unix": payload_ts if payload_ts > 0 else env_ts,
		"migrated_from_v1": bool(validated.get("migrated_from_v1", false)),
		"enveloped": true,
	}


static func _write_local_atomic_with_backups(
	envelope_text: String,
	expected_sha256: String,
	base_path: String
) -> bool:
	var tmp_path: String = get_tmp_path(base_path)
	var abs_primary: String = ProjectSettings.globalize_path(base_path)
	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path)

	var parent_dir: String = abs_primary.get_base_dir()
	if not parent_dir.is_empty() and not DirAccess.dir_exists_absolute(parent_dir):
		if DirAccess.make_dir_recursive_absolute(parent_dir) != OK:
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
	# Only rotate existing primary into .bak1 if primary is valid so corrupt saves never poison backups.
	if FileAccess.file_exists(base_path):
		var cur_valid: Dictionary = parse_and_verify(_read_file_text(base_path), true)
		if bool(cur_valid.get("valid", false)):
			for slot: int in range(MAX_BACKUPS - 1, 0, -1):
				var src_bak: String = get_backup_path(slot, base_path)
				var dst_bak: String = get_backup_path(slot + 1, base_path)
				if FileAccess.file_exists(src_bak):
					DirAccess.rename_absolute(
						ProjectSettings.globalize_path(src_bak),
						ProjectSettings.globalize_path(dst_bak)
					)
			DirAccess.rename_absolute(abs_primary, ProjectSettings.globalize_path(get_backup_path(1, base_path)))

	# Step 4: Atomic promotion (.tmp -> primary)
	if DirAccess.rename_absolute(abs_tmp, abs_primary) != OK:
		var bak1_path: String = get_backup_path(1, base_path)
		if not FileAccess.file_exists(base_path) and FileAccess.file_exists(bak1_path):
			DirAccess.rename_absolute(ProjectSettings.globalize_path(bak1_path), abs_primary)
		return false

	return true


static func _load_local_with_recovery(base_path: String) -> Dictionary:
	if FileAccess.file_exists(base_path):
		var parsed_primary: Dictionary = parse_and_verify(_read_file_text(base_path), true)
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
		var parsed_bak: Dictionary = parse_and_verify(_read_file_text(bak_path), true)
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

	# Deterministic strictly-higher progression comparator: total_ascensions -> lifetime_scrap -> saved_at_unix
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
			cloud_wins = (int(cloud_prog["saved_at_unix"]) > int(local_prog["saved_at_unix"]))

	var winner: Dictionary = cloud_entry.duplicate() if cloud_wins else local_entry.duplicate()
	winner["conflict_resolved"] = true
	return winner


static func _extract_progression_key(entry: Dictionary) -> Dictionary:
	var payload: Dictionary = entry.get("payload", {}) as Dictionary
	var econ: Dictionary = payload.get("economy", {}) as Dictionary
	var asc: int = SaveSanitizerScript.sanitize_int(econ.get("total_ascensions", 0), 0, 1000000, 0)
	var life: float = SaveSanitizerScript.sanitize_non_neg_float(econ.get("lifetime_scrap", 0.0), 0.0)
	var ledger_v: Variant = econ.get("ledger", {})
	if ledger_v is Dictionary:
		var scrap_acct_v: Variant = (ledger_v as Dictionary).get("scrap", {})
		if scrap_acct_v is Dictionary:
			var l_life: float = SaveSanitizerScript.sanitize_non_neg_float((scrap_acct_v as Dictionary).get("lifetime_earned", 0.0), 0.0)
			life = maxf(life, l_life)
	var ts: int = SaveSanitizerScript.sanitize_int(entry.get("saved_at_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
	if ts <= 0:
		ts = SaveSanitizerScript.sanitize_int(payload.get("saved_unix", 0), 0, int(MAX_UNIX_TIMESTAMP), 0)
	return {
		"total_ascensions": asc,
		"lifetime_scrap": life,
		"saved_at_unix": ts,
	}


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
		return 0.0 if (is_nan(f) or is_inf(f)) else f
	return v


static func _strip_whitespace(text: String) -> String:
	return text.replace(" ", "").replace("\n", "").replace("\r", "").replace("\t", "")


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
		var is_digit: bool = (c >= 48 and c <= 57)
		var is_lower: bool = (c >= 97 and c <= 102)
		var is_upper: bool = (c >= 65 and c <= 70)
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
