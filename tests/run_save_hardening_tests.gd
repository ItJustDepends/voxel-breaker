extends SceneTree

## Automated Save Hardening & Fault-Injection Test Suite
## Runs 100% isolated in user://_save_hardening_test_suite/ and cleans up every
## temporary file & directory on exit so user://incremental_save.json is NEVER touched.
##
## Coverage:
##  (a) Atomic save + SHA-256 integrity envelope + .bak1/.bak2/.bak3 rotation + full v2 ledger
##  (b) SteamBridge.save_cloud_json() / load_cloud_json() NEVER touch local files when offline
##  (c) Truncated / interrupted .tmp file leaves primary intact
##  (d) Corrupted JSON primary (and missing primary) recover cleanly from .bak1
##  (e) Tampered SHA-256 primary + bad .bak1 recover from .bak2 (and .bak3 deep fallback)
##  (f) Strict schema rejection + NaN / Inf / negative currency & invalid level sanitization
##  (g) Seamless v1 -> v2 schema migration
##  (h) Independent Steam Cloud conflict resolution (local wins, cloud wins, corrupted cloud ignored)
##      + signed offline progress cap & backward clock-skew guards
##  (i) Milestone 3 / Demolition-Contracts save compatibility (legacy pre-M3 v2 defaults,
##      settled totals & replay guard across save/reload/rollback, unfinished cancellation,
##      and corrupted/wrong-type contract field sanitization)
##  (j) Milestone 4 SHA-256 Save Export/Import ("VS1:<base64>"), non-mutating validation,
##      atomic import with .bak1 backup rotation, tampered export rejection, pre-M4 v2
##      backward compatibility, and M4 field/settings sanitization
##  (k) Milestone 5 Projectile Evolution Tree persistence, pre-M5 v2 backward compatibility,
##      and toxic/locked/cross-element evolution sanitization
##  (l) Milestone 6 Boss Megastructure persistence (bosses_defeated & boss_records),
##      pre-M6 v2 backward compatibility, and toxic/unknown-boss sanitization
##  (m) Milestone 7 Prestige Skill Tree (prestige_ranks) & Programmable Foreman
##      (foreman_config) persistence, pre-M7 backward compatibility, and sanitization
##  (n) Milestone 8 Boss Equipment (equipment_owned & equipped_gear) & Collection Museum
##      persistence, pre-M8 backward compatibility, and unowned/cross-slot sanitization.
##  (o) Milestone 10 Playable Characters (characters_unlocked & active_character_id)
##      persistence, Ascension retention, pre-M10 backward compatibility, and toxic sanitization.
##  (p) Milestone 12 Void 6th Evolution Tree, Void Mantle & Mastery Trials (trials_completed)
##      persistence, Ascension retention, pre-M12 backward compatibility, and toxic sanitization.

const SaveManagerScript := preload("res://scripts/incremental/save_manager.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")

const TEST_DIR := "user://_save_hardening_test_suite"
const TEST_SAVE_PATH := "user://_save_hardening_test_suite/incremental_save.json"
const OFFLINE_PROBE_FILE := "_save_hardening_offline_probe_never_create.json"

var _passed: int = 0
var _failed: int = 0


class MockSim extends RefCounted:
	var economy: RefCounted = null
	var contracts: RefCounted = null
	var stage_number: int = 1
	var material_tier: int = 1
	var high_score: int = 0

	func _init() -> void:
		economy = EconomyStateScript.new()
		contracts = ContractStateScript.new()


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		printerr("[FAIL] %s" % label)


func _initialize() -> void:
	print("=== Save Hardening & Fault-Injection Test Suite ===")
	call_deferred("_run_all")


func _run_all() -> void:
	# Snapshot real user://incremental_save.json metadata so we prove we NEVER touch it
	var real_save_path: String = SaveManagerScript.LOCAL_SAVE_PATH
	var real_existed_before: bool = FileAccess.file_exists(real_save_path)
	var real_sha_before: String = _read_text(real_save_path).sha256_text() if real_existed_before else ""

	# Isolate all SaveManager local I/O to our temp directory
	_cleanup_test_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	SaveManagerScript.set_save_path_override(TEST_SAVE_PATH)

	_test_a_atomic_save_and_backup_rotation()
	_test_b_steam_bridge_offline_isolation()
	_test_c_truncated_tmp_leaves_primary_intact()
	_test_d_corrupted_json_primary_recovers_from_bak1()
	_test_e_tampered_sha256_recovers_from_bak2_and_bak3()
	_test_f_schema_validation_and_nan_inf_negative_sanitization()
	_test_g_v1_to_v2_migration()
	_test_h_cloud_conflict_resolution_and_offline_guards()
	_test_i_milestone3_contracts_save_compatibility()
	_test_j_milestone4_export_import_and_sanitization()
	_test_k_milestone5_evolutions_save_hardening()
	_test_l_milestone6_bosses_save_hardening()
	_test_m_milestone7_prestige_and_foreman_save_hardening()
	_test_n_milestone8_equipment_and_collection_save_hardening()
	_test_o_milestone10_characters_save_hardening()
	_test_p_milestone12_void_and_trials_save_hardening()
	_test_q_milestone19_synergies_save_hardening()
	_test_r_milestone20_qol_save_hardening()
	_test_s_milestone22_heart_and_soul_save_hardening()
	_test_t_milestone26b_training_mastery_save_hardening()

	# Clean up all isolated files and restore SaveManager default path
	SaveManagerScript.clear_save_path_override()
	_cleanup_test_dir()
	if FileAccess.file_exists("user://" + OFFLINE_PROBE_FILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://" + OFFLINE_PROBE_FILE))

	# Prove real user://incremental_save.json was NEVER created or altered
	var real_existed_after: bool = FileAccess.file_exists(real_save_path)
	var real_sha_after: String = _read_text(real_save_path).sha256_text() if real_existed_after else ""
	_assert(
		real_existed_before == real_existed_after and real_sha_before == real_sha_after,
		"Isolation: real user://incremental_save.json untouched & unpolluted"
	)

	print("=== Save Hardening Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


# ==============================================================================
# (a) Atomic Save + Integrity Envelope + SHA-256 + .bak1/.bak2/.bak3 Rotation
# ==============================================================================
func _test_a_atomic_save_and_backup_rotation() -> void:
	_reset_isolated()

	var scrap_seq: Array[float] = [1100.0, 2200.0, 3300.0, 4400.0, 5500.0]
	for i: int in range(scrap_seq.size()):
		var sim := MockSim.new()
		sim.stage_number = i + 2
		sim.material_tier = 1 + (i % 3)
		sim.high_score = (i + 1) * 10000
		sim.economy.scrap = scrap_seq[i]
		sim.economy.run_scrap = scrap_seq[i]
		sim.economy.lifetime_scrap = scrap_seq[i] * 10.0
		sim.economy.ledger.grant_raw("shards", float(i + 5), "core_break")
		sim.economy.ledger.grant_raw("essence", float((i + 1) * 12.5), "reaction")
		sim.economy.ledger.grant_raw("permits", float(i + 1), "ascension")
		sim.economy.ledger.grant_raw("relics", float(i), "stage_clear")
		sim.economy.total_permits_earned = i + 1
		sim.economy.total_ascensions = 1
		sim.economy.highest_stage_cleared = i + 1
		sim.economy.highest_post_asc_stage = i + 1
		sim.economy.first_clear_stages[i + 1] = true
		sim.economy.refinery_counts["ref_scrap_to_shards"] = i + 1
		sim.economy.levels["crew_rookie_batter"] = i + 3
		sim.economy.recompute_stats()

		var ok: bool = SaveManagerScript.save_game(sim, null)
		_assert(ok, "(a) Save #%d succeeds atomically" % (i + 1))
		_assert(not FileAccess.file_exists(SaveManagerScript.get_tmp_path()), "(a) Save #%d leaves no orphan .tmp file" % (i + 1))

		if i == 0:
			_assert(not FileAccess.file_exists(SaveManagerScript.get_backup_path(1)), "(a) Save #1 creates no .bak1 yet")
		elif i == 1:
			_assert(FileAccess.file_exists(SaveManagerScript.get_backup_path(1)), "(a) Save #2 rotates S1 -> .bak1")
			_assert(not FileAccess.file_exists(SaveManagerScript.get_backup_path(2)), "(a) Save #2 has no .bak2 yet")
		elif i == 2:
			_assert(FileAccess.file_exists(SaveManagerScript.get_backup_path(2)), "(a) Save #3 rotates S1 -> .bak2")
		elif i == 3:
			_assert(FileAccess.file_exists(SaveManagerScript.get_backup_path(3)), "(a) Save #4 rotates S1 -> .bak3")

	# Verify exact envelope structure & SHA-256 checksum on primary
	var primary_text: String = _read_text(TEST_SAVE_PATH)
	var env_parser := JSON.new()
	_assert(env_parser.parse(primary_text) == OK and env_parser.data is Dictionary, "(a) Primary save is valid JSON Dictionary")
	var env: Dictionary = env_parser.data as Dictionary
	_assert(
		int(env.get("envelope_version", 0)) == 1
		and env.has("sha256")
		and str(env["sha256"]).length() == 64
		and int(env.get("saved_at_unix", 0)) > 1000000
		and env.get("payload", null) is Dictionary,
		"(a) Envelope contains envelope_version=1, 64-hex sha256, saved_at_unix, payload"
	)
	var recomputed_sha: String = SaveManagerScript.compute_payload_sha256(env["payload"] as Dictionary)
	_assert(recomputed_sha == str(env["sha256"]), "(a) Primary SHA-256 matches canonical payload digest")

	# Verify exact backup rotation order after 5 saves: primary=5500, bak1=4400, bak2=3300, bak3=2200
	var p_scrap: float = _read_saved_scrap(TEST_SAVE_PATH)
	var b1_scrap: float = _read_saved_scrap(SaveManagerScript.get_backup_path(1))
	var b2_scrap: float = _read_saved_scrap(SaveManagerScript.get_backup_path(2))
	var b3_scrap: float = _read_saved_scrap(SaveManagerScript.get_backup_path(3))
	_assert(
		is_equal_approx(p_scrap, 5500.0)
		and is_equal_approx(b1_scrap, 4400.0)
		and is_equal_approx(b2_scrap, 3300.0)
		and is_equal_approx(b3_scrap, 2200.0),
		"(a) Rotation order exact after 5 saves (primary=%.0f, bak1=%.0f, bak2=%.0f, bak3=%.0f)"
		% [p_scrap, b1_scrap, b2_scrap, b3_scrap]
	)

	# Verify full v2 CurrencyLedger + metadata round-trip
	var sim_loaded := MockSim.new()
	var res: Dictionary = SaveManagerScript.load_game(sim_loaded, null)
	_assert(
		bool(res.get("loaded", false))
		and not bool(res.get("recovered_from_backup", true))
		and int(res.get("backup_slot", -1)) == 0
		and int(res.get("schema", 0)) == 2
		and is_equal_approx(sim_loaded.economy.scrap, 5500.0)
		and sim_loaded.economy.core_shards == 9
		and is_equal_approx(sim_loaded.economy.essence, 62.5)
		and sim_loaded.economy.demolition_permits == 5
		and sim_loaded.economy.relics == 4
		and sim_loaded.economy.get_level("crew_rookie_batter") == 7
		and sim_loaded.economy.highest_stage_cleared == 5
		and int(sim_loaded.economy.refinery_counts.get("ref_scrap_to_shards", 0)) == 5
		and sim_loaded.stage_number == 6,
		"(a) Full v2 5-currency CurrencyLedger & metadata round-trip exact"
	)


# ==============================================================================
# (b) SteamBridge Offline Isolation (NEVER touches local files!)
# ==============================================================================
func _test_b_steam_bridge_offline_isolation() -> void:
	_reset_isolated()
	var sb: Node = SteamBridgeScript.new()
	sb.steam_available = false

	var probe_path: String = "user://" + OFFLINE_PROBE_FILE
	if FileAccess.file_exists(probe_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(probe_path))

	var saved_offline: bool = sb.call("save_cloud_json", OFFLINE_PROBE_FILE, '{"tamper":"should_never_write"}')
	_assert(not saved_offline, "(b) Offline SteamBridge.save_cloud_json() returns false")
	_assert(
		not FileAccess.file_exists(probe_path),
		"(b) Offline SteamBridge.save_cloud_json() NEVER creates local user:// file"
	)

	# Write a local file directly and prove load_cloud_json() does NOT fall back to reading local disk
	_write_text(probe_path, '{"local_only":true}')
	var loaded_offline: String = str(sb.call("load_cloud_json", OFFLINE_PROBE_FILE))
	_assert(
		loaded_offline.is_empty(),
		"(b) Offline SteamBridge.load_cloud_json() returns empty and NEVER reads local disk"
	)
	var overwrite_attempt: bool = sb.call("save_cloud_json", OFFLINE_PROBE_FILE, "NON_ATOMIC_GARBAGE")
	_assert(
		not overwrite_attempt and _read_text(probe_path) == '{"local_only":true}',
		"(b) Offline SteamBridge.save_cloud_json() NEVER overwrites existing local file"
	)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(probe_path))

	# Prove SaveManager.save_game(sim, offline_steam_bridge) keeps primary intact & signed
	var sim := MockSim.new()
	sim.economy.scrap = 8888.0
	sim.economy.lifetime_scrap = 8888.0
	var ok: bool = SaveManagerScript.save_game(sim, sb)
	var verified: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	_assert(
		ok and bool(verified.get("valid", false)) and bool(verified.get("enveloped", false)),
		"(b) SaveManager.save_game(sim, offline SteamBridge) preserves atomic signed envelope"
	)

	# Prove test-only in-memory cloud store works without touching disk & sanitizes path traversal
	var mock_cloud: Dictionary = {}
	sb.call("set_test_cloud_store", mock_cloud)
	var mock_ok: bool = sb.call("save_cloud_json", "../../" + OFFLINE_PROBE_FILE, '{"cloud":1}')
	var mock_read: String = str(sb.call("load_cloud_json", OFFLINE_PROBE_FILE))
	_assert(
		mock_ok
		and mock_read == '{"cloud":1}'
		and mock_cloud.has(OFFLINE_PROBE_FILE)
		and not FileAccess.file_exists(probe_path),
		"(b) SteamBridge test cloud store stays 100% in-memory and sanitizes path traversal"
	)
	sb.call("clear_test_cloud_store")
	sb.free()


# ==============================================================================
# (c) Truncated / Interrupted .tmp File Leaves Primary Intact
# ==============================================================================
func _test_c_truncated_tmp_leaves_primary_intact() -> void:
	_reset_isolated()

	var sim1 := MockSim.new()
	sim1.stage_number = 3
	sim1.economy.scrap = 42000.0
	sim1.economy.lifetime_scrap = 90000.0
	_assert(SaveManagerScript.save_game(sim1, null), "(c) Primary save S1 written cleanly")

	# Simulate crashed mid-write truncated .tmp left behind on disk
	var tmp_path: String = SaveManagerScript.get_tmp_path()
	_write_text(tmp_path, '{"envelope_version":1,"sha256":"deadbeef","payload":{"schema":2,"econ')
	_assert(FileAccess.file_exists(tmp_path), "(c) Fault injected: truncated .tmp exists beside primary")

	var sim_reload := MockSim.new()
	var res: Dictionary = SaveManagerScript.load_game(sim_reload, null)
	_assert(
		bool(res.get("loaded", false))
		and not bool(res.get("recovered_from_backup", true))
		and is_equal_approx(sim_reload.economy.scrap, 42000.0)
		and sim_reload.stage_number == 3,
		"(c) Truncated .tmp ignored; primary save loads intact"
	)

	# Subsequent save cleanly overwrites .tmp and promotes atomically
	sim_reload.economy.scrap = 64000.0
	sim_reload.economy.lifetime_scrap = 120000.0
	_assert(SaveManagerScript.save_game(sim_reload, null), "(c) Next save recovers from stale .tmp cleanly")
	_assert(not FileAccess.file_exists(tmp_path), "(c) Stale .tmp cleaned after atomic rename")
	_assert(
		is_equal_approx(_read_saved_scrap(TEST_SAVE_PATH), 64000.0)
		and is_equal_approx(_read_saved_scrap(SaveManagerScript.get_backup_path(1)), 42000.0),
		"(c) Primary promoted to 64000 and previous primary rotated to .bak1"
	)


# ==============================================================================
# (d) Corrupted JSON Primary (and Missing Primary) Recovers Cleanly from .bak1
# ==============================================================================
func _test_d_corrupted_json_primary_recovers_from_bak1() -> void:
	_reset_isolated()

	var sim1 := MockSim.new()
	sim1.stage_number = 2
	sim1.economy.scrap = 15000.0
	sim1.economy.lifetime_scrap = 25000.0
	SaveManagerScript.save_game(sim1, null)

	var sim2 := MockSim.new()
	sim2.stage_number = 4
	sim2.economy.scrap = 77000.0
	sim2.economy.lifetime_scrap = 99000.0
	SaveManagerScript.save_game(sim2, null)

	# Fault 1: Truncated / invalid JSON primary
	_write_text(TEST_SAVE_PATH, '{"envelope_version":1,"sha256":"abc","payload":{CORRUPT_TRUNCATED')
	var sim_rec1 := MockSim.new()
	var res1: Dictionary = SaveManagerScript.load_game(sim_rec1, null)
	_assert(
		bool(res1.get("loaded", false))
		and bool(res1.get("recovered_from_backup", false))
		and int(res1.get("backup_slot", 0)) == 1
		and is_equal_approx(sim_rec1.economy.scrap, 15000.0)
		and sim_rec1.stage_number == 2,
		"(d) Corrupted JSON primary auto-recovers from .bak1 (slot=1, scrap=15000)"
	)

	# Verify saving while primary is corrupted does NOT poison .bak1 with corrupt primary
	var sim3 := MockSim.new()
	sim3.economy.scrap = 30000.0
	sim3.economy.lifetime_scrap = 40000.0
	_assert(SaveManagerScript.save_game(sim3, null), "(d) Saving over corrupted primary succeeds")
	var bak1_check: Dictionary = SaveManagerScript.parse_and_verify(_read_text(SaveManagerScript.get_backup_path(1)), true)
	_assert(
		bool(bak1_check.get("valid", false))
		and is_equal_approx(_read_saved_scrap(SaveManagerScript.get_backup_path(1)), 15000.0),
		"(d) Corrupted primary never poisons .bak1 backup ring"
	)

	# Fault 2: Missing primary file recovers from .bak1
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_PATH))
	var sim_rec2 := MockSim.new()
	var res2: Dictionary = SaveManagerScript.load_game(sim_rec2, null)
	_assert(
		bool(res2.get("loaded", false))
		and bool(res2.get("recovered_from_backup", false))
		and int(res2.get("backup_slot", 0)) == 1
		and is_equal_approx(sim_rec2.economy.scrap, 15000.0),
		"(d) Missing primary auto-recovers from .bak1 (slot=1)"
	)


# ==============================================================================
# (e) Tampered SHA-256 Primary + Bad .bak1 Recovers from .bak2 (and .bak3)
# ==============================================================================
func _test_e_tampered_sha256_recovers_from_bak2_and_bak3() -> void:
	_reset_isolated()

	# Create 4 saves so primary=S4(4000), bak1=S3(3000), bak2=S2(2000), bak3=S1(1000)
	for k: int in range(1, 5):
		var s := MockSim.new()
		s.stage_number = k
		s.economy.scrap = float(k * 1000)
		s.economy.lifetime_scrap = float(k * 1000)
		SaveManagerScript.save_game(s, null)

	# Tamper primary payload value WITHOUT updating SHA-256
	var p_parser := JSON.new()
	p_parser.parse(_read_text(TEST_SAVE_PATH))
	var p_env: Dictionary = p_parser.data as Dictionary
	var p_payload: Dictionary = p_env["payload"] as Dictionary
	var p_econ: Dictionary = p_payload["economy"] as Dictionary
	p_econ["scrap"] = 999999999.0
	(p_econ["ledger"] as Dictionary)["scrap"]["current"] = 999999999.0
	_write_text(TEST_SAVE_PATH, JSON.stringify(p_env, "", true))

	var p_verify: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	_assert(
		not bool(p_verify.get("valid", true)) and str(p_verify.get("reason", "")) == "sha256_mismatch",
		"(e) Tampered primary payload rejected with reason=sha256_mismatch"
	)

	# Tamper .bak1 SHA-256 digest by flipping first hex char
	var b1_path: String = SaveManagerScript.get_backup_path(1)
	var b1_parser := JSON.new()
	b1_parser.parse(_read_text(b1_path))
	var b1_env: Dictionary = b1_parser.data as Dictionary
	var orig_sha: String = str(b1_env["sha256"])
	var bad_first: String = "0" if orig_sha.substr(0, 1) != "0" else "f"
	b1_env["sha256"] = bad_first + orig_sha.substr(1)
	_write_text(b1_path, JSON.stringify(b1_env, "", true))

	var b1_verify: Dictionary = SaveManagerScript.parse_and_verify(_read_text(b1_path), false)
	_assert(
		not bool(b1_verify.get("valid", true)) and str(b1_verify.get("reason", "")) == "sha256_mismatch",
		"(e) Tampered .bak1 SHA-256 rejected with reason=sha256_mismatch"
	)

	# Load should walk past primary and .bak1 and recover cleanly from .bak2 (S2 = 2000)
	var sim_rec2 := MockSim.new()
	var res2: Dictionary = SaveManagerScript.load_game(sim_rec2, null)
	_assert(
		bool(res2.get("loaded", false))
		and bool(res2.get("recovered_from_backup", false))
		and int(res2.get("backup_slot", 0)) == 2
		and is_equal_approx(sim_rec2.economy.scrap, 2000.0)
		and sim_rec2.stage_number == 2,
		"(e) Tampered primary + bad .bak1 auto-recovers cleanly from .bak2 (slot=2, scrap=2000)"
	)

	# Also tamper .bak2 saved_at_unix -> should recover all the way from .bak3 (S1 = 1000)
	var b2_path: String = SaveManagerScript.get_backup_path(2)
	var b2_parser := JSON.new()
	b2_parser.parse(_read_text(b2_path))
	var b2_env: Dictionary = b2_parser.data as Dictionary
	b2_env["saved_at_unix"] = int(b2_env["saved_at_unix"]) - 86400
	_write_text(b2_path, JSON.stringify(b2_env, "", true))

	var sim_rec3 := MockSim.new()
	var res3: Dictionary = SaveManagerScript.load_game(sim_rec3, null)
	_assert(
		bool(res3.get("loaded", false))
		and bool(res3.get("recovered_from_backup", false))
		and int(res3.get("backup_slot", 0)) == 3
		and is_equal_approx(sim_rec3.economy.scrap, 1000.0)
		and sim_rec3.stage_number == 1,
		"(e) Tampered .bak2 timestamp walks cleanly to .bak3 (slot=3, scrap=1000)"
	)

	# Corrupt .bak3 too -> graceful failure (loaded=false, no crash)
	_write_text(SaveManagerScript.get_backup_path(3), "not json at all")
	var sim_none := MockSim.new()
	var res_none: Dictionary = SaveManagerScript.load_game(sim_none, null)
	_assert(
		not bool(res_none.get("loaded", true)) and int(res_none.get("backup_slot", -1)) == 0,
		"(e) All slots corrupted returns loaded=false cleanly without crash"
	)


# ==============================================================================
# (f) Strict Schema Validation & NaN / Inf / Negative Value Sanitization
# ==============================================================================
func _test_f_schema_validation_and_nan_inf_negative_sanitization() -> void:
	_reset_isolated()

	# Strict structural rejections
	_assert(not bool(SaveManagerScript.parse_and_verify("[1,2,3]").get("valid", true)), "(f) Rejects JSON array root")
	_assert(not bool(SaveManagerScript.parse_and_verify('"hello"').get("valid", true)), "(f) Rejects JSON string root")
	_assert(not bool(SaveManagerScript.parse_and_verify('{"schema":2,"stage_number":3}').get("valid", true)), "(f) Rejects missing economy section")
	_assert(not bool(SaveManagerScript.parse_and_verify('{"schema":2,"economy":"bad"}').get("valid", true)), "(f) Rejects non-dict economy section")
	_assert(not bool(SaveManagerScript.parse_and_verify('{"schema":2,"economy":{}}').get("valid", true)), "(f) Rejects empty economy section")
	_assert(not bool(SaveManagerScript.parse_and_verify('{"schema":99,"economy":{"scrap":10}}').get("valid", true)), "(f) Rejects unsupported schema version 99")
	_assert(not bool(SaveManagerScript.parse_and_verify('{"schema":2,"economy":{"scrap":10,"levels":[1,2,3]}}').get("valid", true)), "(f) Rejects non-dict levels")

	# Inject NaN / Inf / negative currencies, out-of-range plot tier, negative & over-cap levels
	var now_i: int = int(Time.get_unix_time_from_system())
	var toxic_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": -5,
		"material_tier": 0,
		"high_score": -999,
		"economy": {
			"version": 3,
			"scrap": -5000.0,
			"lifetime_scrap": "Inf",
			"run_scrap": "NaN",
			"core_shards": -12,
			"demolition_permits": -3,
			"total_permits_earned": -7,
			"total_ascensions": -2,
			"plot_tier_unlocked": 99,
			"ema_scrap_per_sec": "-Inf",
			"ledger": {
				"scrap": {
					"current": -5000.0,
					"run_earned": "NaN",
					"lifetime_earned": "Inf",
					"peak_balance": "-Infinity",
					"unlocked": false,
					"ema_rate": "NaN",
					"peak_rate": "Inf",
					"source_breakdown": {"voxels": -100.0, "bad": "NaN", "good": 250.0},
				},
				"shards": {"current": -12, "lifetime_earned": -4, "unlocked": true},
				"essence": {"current": "Infinity", "lifetime_earned": "NaN", "unlocked": true},
				"permits": {"current": -3, "lifetime_earned": -3, "unlocked": false},
				"relics": {"current": "NaN", "lifetime_earned": 2, "unlocked": true},
			},
			"levels": {
				"crew_rookie_batter": -7,
				"exp_plot_tier_1": 999,
				"upg_ball_dmg": "NaN",
				"crew_pitching_cannon": 3,
			},
		},
	}

	# Wrap in a valid signed envelope (using compute_payload_sha256 on raw toxic payload)
	var raw_env: Dictionary = {
		"envelope_version": 1,
		"sha256": SaveManagerScript.compute_payload_sha256(toxic_payload),
		"saved_at_unix": now_i,
		"payload": SaveManagerScript._canonicalize_for_hash(toxic_payload),
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(raw_env, "", true))

	var sim_san := MockSim.new()
	var res: Dictionary = SaveManagerScript.load_game(sim_san, null)
	_assert(bool(res.get("loaded", false)), "(f) Sanitized toxic payload loads safely without crash")
	_assert(
		not is_nan(sim_san.economy.scrap)
		and not is_inf(sim_san.economy.scrap)
		and is_equal_approx(sim_san.economy.scrap, 0.0)
		and not is_nan(sim_san.economy.lifetime_scrap)
		and not is_inf(sim_san.economy.lifetime_scrap)
		and is_equal_approx(sim_san.economy.lifetime_scrap, 0.0)
		and not is_nan(sim_san.economy.essence)
		and not is_inf(sim_san.economy.essence)
		and is_equal_approx(sim_san.economy.essence, 0.0)
		and not is_nan(sim_san.economy.ema_scrap_per_sec)
		and not is_inf(sim_san.economy.ema_scrap_per_sec)
		and is_equal_approx(sim_san.economy.ema_scrap_per_sec, 0.0),
		"(f) All NaN/Inf/negative floats clamped cleanly to 0.0"
	)
	_assert(
		sim_san.economy.core_shards == 0
		and sim_san.economy.demolition_permits == 0
		and sim_san.economy.relics == 0
		and sim_san.economy.total_ascensions == 0
		and sim_san.economy.plot_tier_unlocked == 3
		and sim_san.stage_number == 1
		and sim_san.material_tier == 1
		and sim_san.high_score == 0
		and sim_san.economy.ledger.is_unlocked("scrap"),
		"(f) Negative ints clamped >=0, stage/tier clamped >=1, plot_tier clamped <=3, scrap stays unlocked"
	)
	_assert(
		sim_san.economy.get_level("crew_rookie_batter") == 0
		and sim_san.economy.get_level("exp_plot_tier_1") == 1
		and sim_san.economy.get_level("upg_ball_dmg") == 0
		and sim_san.economy.get_level("crew_pitching_cannon") == 3,
		"(f) Negative/NaN levels clamped to 0, over-cap exp_plot_tier_1 clamped to max_level=1, valid level=3 preserved"
	)


# ==============================================================================
# (g) Seamless v1 -> v2 Schema Migration
# ==============================================================================
func _test_g_v1_to_v2_migration() -> void:
	_reset_isolated()

	var now_f: float = float(int(Time.get_unix_time_from_system()))
	var legacy_v1: Dictionary = {
		"schema": 1,
		"saved_unix": now_f,
		"stage_number": 4,
		"material_tier": 2,
		"high_score": 42500,
		"economy": {
			"version": 2,
			"scrap": 75000.0,
			"run_scrap": 75000.0,
			"lifetime_scrap": 12000000.0,
			"core_shards": 14,
			"demolition_permits": 2,
			"total_permits_earned": 3,
			"total_ascensions": 1,
			"plot_tier_unlocked": 1,
			"farm_current_tier": false,
			"auto_advance_enabled": true,
			"ema_scrap_per_sec": 250.0,
			"levels": {
				"crew_rookie_batter": 5,
				"exp_plot_tier_1": 1,
			},
		},
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(legacy_v1))

	var sim_v2 := MockSim.new()
	var res: Dictionary = SaveManagerScript.load_game(sim_v2, null)
	_assert(
		bool(res.get("loaded", false))
		and int(res.get("schema", 0)) == 2
		and bool(res.get("migrated_from_v1", false)),
		"(g) Legacy un-enveloped v1 save loads & reports migrated_from_v1=true, schema=2"
	)
	_assert(
		is_equal_approx(sim_v2.economy.scrap, 75000.0)
		and is_equal_approx(sim_v2.economy.lifetime_scrap, 12000000.0)
		and sim_v2.economy.core_shards == 14
		and sim_v2.economy.demolition_permits == 2
		and sim_v2.economy.total_permits_earned == 3
		and sim_v2.economy.total_ascensions == 1
		and sim_v2.economy.highest_stage_cleared == 3
		and sim_v2.economy.ledger.is_unlocked("scrap")
		and sim_v2.economy.ledger.is_unlocked("shards")
		and sim_v2.economy.ledger.is_unlocked("essence")
		and sim_v2.economy.ledger.is_unlocked("permits")
		and sim_v2.economy.ledger.is_discovered("relics")
		and sim_v2.economy.get_level("crew_rookie_batter") == 5
		and sim_v2.economy.plot_tier_unlocked == 1
		and sim_v2.stage_number == 4
		and sim_v2.high_score == 42500,
		"(g) v1 -> v2 migration populates full 5-currency ledger, unlocks, levels & stage accurately"
	)

	# Re-saving upgrades legacy file cleanly into a verified SHA-256 v2 envelope
	_assert(SaveManagerScript.save_game(sim_v2, null), "(g) Re-saving migrated v1 upgrades to signed v2 envelope")
	var post_verify: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	_assert(
		bool(post_verify.get("valid", false))
		and bool(post_verify.get("enveloped", false))
		and not bool(post_verify.get("migrated_from_v1", true)),
		"(g) Upgraded save on disk passes strict enveloped v2 SHA-256 verification"
	)


# ==============================================================================
# (h) Explicit Cloud Conflict Resolution + Offline Progress & Clock-Skew Guards
# ==============================================================================
func _test_h_cloud_conflict_resolution_and_offline_guards() -> void:
	_reset_isolated()
	var sb: Node = SteamBridgeScript.new()
	var mock_cloud: Dictionary = {}
	sb.call("set_test_cloud_store", mock_cloud)

	var base_ts: int = int(Time.get_unix_time_from_system())

	# Case H1: Local ahead on total_ascensions (2 vs 1), even with lower scrap & older timestamp -> LOCAL wins
	_write_signed_save(TEST_SAVE_PATH, 2, 500.0, 100.0, 3, base_ts - 500)
	mock_cloud[SaveManagerScript.SAVE_FILENAME] = _make_signed_save_text(1, 999999999.0, 999.0, 9, base_ts)
	var sim_h1 := MockSim.new()
	var r1: Dictionary = SaveManagerScript.load_game(sim_h1, sb)
	_assert(
		bool(r1.get("loaded", false))
		and str(r1.get("source", "")) == "local"
		and bool(r1.get("conflict_resolved", false))
		and sim_h1.economy.total_ascensions == 2,
		"(h1) Conflict: local ahead on total_ascensions (2 > 1) beats cloud"
	)

	# Case H2: Cloud ahead on total_ascensions (3 vs 2) -> CLOUD wins
	mock_cloud[SaveManagerScript.SAVE_FILENAME] = _make_signed_save_text(3, 100.0, 50.0, 5, base_ts - 900)
	var sim_h2 := MockSim.new()
	var r2: Dictionary = SaveManagerScript.load_game(sim_h2, sb)
	_assert(
		bool(r2.get("loaded", false))
		and str(r2.get("source", "")) == "cloud"
		and bool(r2.get("conflict_resolved", false))
		and sim_h2.economy.total_ascensions == 3,
		"(h2) Conflict: cloud ahead on total_ascensions (3 > 2) wins"
	)

	# Case H3: Same ascensions (1 == 1), Local ahead on lifetime_scrap (500K > 400K) -> LOCAL wins
	_write_signed_save(TEST_SAVE_PATH, 1, 500000.0, 2000.0, 4, base_ts - 600)
	mock_cloud[SaveManagerScript.SAVE_FILENAME] = _make_signed_save_text(1, 400000.0, 1000.0, 2, base_ts)
	var sim_h3 := MockSim.new()
	var r3: Dictionary = SaveManagerScript.load_game(sim_h3, sb)
	_assert(
		bool(r3.get("loaded", false))
		and str(r3.get("source", "")) == "local"
		and is_equal_approx(sim_h3.economy.lifetime_scrap, 500000.0),
		"(h3) Conflict: same ascensions, local ahead on lifetime_scrap (500K > 400K) wins"
	)

	# Case H4: Same ascensions (1 == 1), Cloud ahead on lifetime_scrap (800K > 500K) -> CLOUD wins
	mock_cloud[SaveManagerScript.SAVE_FILENAME] = _make_signed_save_text(1, 800000.0, 3000.0, 6, base_ts - 1000)
	var sim_h4 := MockSim.new()
	var r4: Dictionary = SaveManagerScript.load_game(sim_h4, sb)
	_assert(
		bool(r4.get("loaded", false))
		and str(r4.get("source", "")) == "cloud"
		and is_equal_approx(sim_h4.economy.lifetime_scrap, 800000.0),
		"(h4) Conflict: same ascensions, cloud ahead on lifetime_scrap (800K > 500K) wins"
	)

	# Case H5: Tie on ascensions & lifetime_scrap, Cloud strictly newer saved_at_unix -> CLOUD wins
	_write_signed_save(TEST_SAVE_PATH, 1, 500000.0, 1111.0, 4, base_ts - 200)
	mock_cloud[SaveManagerScript.SAVE_FILENAME] = _make_signed_save_text(1, 500000.0, 2222.0, 5, base_ts)
	var sim_h5 := MockSim.new()
	var r5: Dictionary = SaveManagerScript.load_game(sim_h5, sb)
	_assert(
		bool(r5.get("loaded", false))
		and str(r5.get("source", "")) == "cloud"
		and is_equal_approx(sim_h5.economy.scrap, 2222.0),
		"(h5) Conflict: tie on asc+lifetime, newer cloud saved_at_unix wins"
	)

	# Case H6: Exact tie on all 3 -> LOCAL wins (stale/identical cloud never overwrites local)
	mock_cloud[SaveManagerScript.SAVE_FILENAME] = _make_signed_save_text(1, 500000.0, 3333.0, 6, base_ts - 200)
	var sim_h6 := MockSim.new()
	var r6: Dictionary = SaveManagerScript.load_game(sim_h6, sb)
	_assert(
		bool(r6.get("loaded", false))
		and str(r6.get("source", "")) == "local"
		and is_equal_approx(sim_h6.economy.scrap, 1111.0),
		"(h6) Conflict: exact tie on asc+lifetime+ts favors local"
	)

	# Case H7: Corrupted / tampered / empty / un-enveloped Cloud ignored -> LOCAL wins
	mock_cloud[SaveManagerScript.SAVE_FILENAME] = '{"envelope_version":1,"sha256":"0000000000000000000000000000000000000000000000000000000000000000","saved_at_unix":999999999,"payload":{"schema":2,"economy":{"total_ascensions":99,"lifetime_scrap":9e20}}}'
	var sim_h7a := MockSim.new()
	var r7a: Dictionary = SaveManagerScript.load_game(sim_h7a, sb)
	_assert(
		bool(r7a.get("loaded", false))
		and str(r7a.get("source", "")) == "local"
		and not bool(r7a.get("conflict_resolved", true))
		and sim_h7a.economy.total_ascensions == 1,
		"(h7a) Tampered SHA-256 cloud blob ignored cleanly; local preserved"
	)

	mock_cloud[SaveManagerScript.SAVE_FILENAME] = '{"schema":2,"saved_unix":1700000000,"economy":{"total_ascensions":99,"scrap":9999,"lifetime_scrap":9e20}}'
	var sim_h7b := MockSim.new()
	var r7b: Dictionary = SaveManagerScript.load_game(sim_h7b, sb)
	_assert(
		bool(r7b.get("loaded", false))
		and str(r7b.get("source", "")) == "local"
		and not bool(r7b.get("conflict_resolved", true)),
		"(h7b) Un-enveloped forged cloud blob rejected; local preserved"
	)

	mock_cloud[SaveManagerScript.SAVE_FILENAME] = "{TRUNCATED_CORRUPT_CLOUD"
	var sim_h7c := MockSim.new()
	var r7c: Dictionary = SaveManagerScript.load_game(sim_h7c, sb)
	_assert(
		bool(r7c.get("loaded", false))
		and str(r7c.get("source", "")) == "local",
		"(h7c) Truncated garbage cloud blob ignored cleanly; local preserved"
	)

	# Case H8: Corrupted local primary recovers from .bak1 AND still beats stale cloud!
	_reset_isolated()
	_write_signed_save(SaveManagerScript.get_backup_path(1), 4, 2000000.0, 50000.0, 7, base_ts - 60)
	_write_text(TEST_SAVE_PATH, "CORRUPTED_PRIMARY")
	mock_cloud[SaveManagerScript.SAVE_FILENAME] = _make_signed_save_text(2, 100000.0, 5000.0, 3, base_ts)
	var sim_h8 := MockSim.new()
	var r8: Dictionary = SaveManagerScript.load_game(sim_h8, sb)
	_assert(
		bool(r8.get("loaded", false))
		and str(r8.get("source", "")) == "local"
		and bool(r8.get("recovered_from_backup", false))
		and int(r8.get("backup_slot", 0)) == 1
		and sim_h8.economy.total_ascensions == 4,
		"(h8) Corrupted primary recovers .bak1 (asc=4) and beats stale cloud (asc=2)"
	)

	# Case H9: Signed offline progress (10h -> clamped 4h cap at 60% eff) & backward clock-skew (0 payout)
	_reset_isolated()
	mock_cloud.clear()
	_write_signed_save(TEST_SAVE_PATH, 0, 100000.0, 5000.0, 2, base_ts - int(10 * 3600), 1000.0)
	var sim_off := MockSim.new()
	var r_off: Dictionary = SaveManagerScript.load_game(sim_off, sb)
	var expected_4h: float = 1000.0 * (4.0 * 3600.0) * 0.60
	_assert(
		bool(r_off.get("loaded", false))
		and is_equal_approx(float(r_off.get("offline_seconds", 0.0)), 4.0 * 3600.0)
		and absf(float(r_off.get("offline_scrap", 0.0)) - expected_4h) < 10.0,
		"(h9a) Signed 10h offline save clamps payout to 4h base cap (payout=%.0f)" % float(r_off.get("offline_scrap", 0.0))
	)

	_write_signed_save(TEST_SAVE_PATH, 0, 100000.0, 5000.0, 2, base_ts + 7200, 1000.0)
	var sim_skew := MockSim.new()
	var r_skew: Dictionary = SaveManagerScript.load_game(sim_skew, sb)
	_assert(
		bool(r_skew.get("loaded", false))
		and float(r_skew.get("offline_seconds", -1.0)) == 0.0
		and float(r_skew.get("offline_scrap", -1.0)) == 0.0,
		"(h9b) Signed future-timestamp save triggers backward clock-skew guard (0 payout)"
	)

	sb.call("clear_test_cloud_store")
	sb.free()


# ==============================================================================
# (i) Milestone 3 / Demolition-Contracts Save Compatibility & Sanitization
# ==============================================================================
func _test_i_milestone3_contracts_save_compatibility() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())
	var turret_ctx: Dictionary = {
		"has_live_turret": true,
		"turret_fired_seen": true,
		"has_parry": true,
		"fire_unlocked": true,
		"frost_unlocked": true,
		"called_shot_target": {
			"active": true,
			"cell": Vector3i(12, 8, 20),
			"world_pos": Vector3(0.0, 4.0, -15.0),
			"label": "Tower Keystone",
		},
	}

	# --- (i1) Legacy pre-M3 v2 save (no contracts / hide_contract_offers / contracts_enabled keys) ---
	var pre_m3_sim := MockSim.new()
	pre_m3_sim.stage_number = 3
	pre_m3_sim.economy.scrap = 32000.0
	pre_m3_sim.economy.lifetime_scrap = 150000.0
	var pre_m3_econ: Dictionary = pre_m3_sim.economy.to_dict()
	pre_m3_econ.erase("contracts_enabled")
	pre_m3_econ.erase("hide_contract_offers")
	var pre_m3_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 3,
		"material_tier": 1,
		"high_score": 12000,
		"highest_stage_cleared": 2,
		"highest_post_asc_stage": 0,
		"first_clear_stages": {"1": true, "2": true},
		"refinery_counts": {},
		"ledger": pre_m3_econ.get("ledger", {}),
		"economy": pre_m3_econ,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_m3_payload, now_i), "", true))

	var sim_pre_m3 := MockSim.new()
	var res_pre: Dictionary = SaveManagerScript.load_game(sim_pre_m3, null)
	_assert(
		bool(res_pre.get("loaded", false))
		and int(res_pre.get("schema", 0)) == 2
		and not bool(res_pre.get("migrated_from_v1", true))
		and sim_pre_m3.economy.contracts_enabled
		and not sim_pre_m3.economy.hide_contract_offers
		and sim_pre_m3.contracts.contracts_enabled
		and not sim_pre_m3.contracts.hide_contract_offers
		and sim_pre_m3.contracts.status == ContractStateScript.STATUS_NONE
		and sim_pre_m3.contracts.lifetime_completed == 0,
		"(i1) Legacy pre-M3 v2 save loads cleanly with safe contract defaults (enabled=true, hide=false)"
	)
	sim_pre_m3.contracts.begin_stage_attempt(3, 303, turret_ctx)
	_assert(
		sim_pre_m3.contracts.status == ContractStateScript.STATUS_OFFERED
		and not sim_pre_m3.contracts.offers.is_empty(),
		"(i1) Post-load legacy pre-M3 save immediately supports fresh contract offers"
	)

	# --- (i2) Completed totals & settled_attempt_ids survive save -> reload -> rollback without duplicate payout ---
	_reset_isolated()
	var sim_c := MockSim.new()
	sim_c.stage_number = 2
	sim_c.economy.scrap = 50000.0
	sim_c.economy.lifetime_scrap = 50000.0

	# Attempt 1: Return to Sender settled
	sim_c.contracts.begin_stage_attempt(2, 101, turret_ctx)
	var aid_1: String = sim_c.contracts.active_attempt_id
	_assert(sim_c.contracts.accept_offer(ContractStateScript.ID_RETURN_TO_SENDER), "(i2) Accepted Return to Sender on attempt 1")
	var obs_1: Dictionary = sim_c.contracts.observe_event({"type": "hazard_parried", "source": "player"})
	var set_1: Dictionary = sim_c.contracts.settle_on_stage_clear(10000.0)
	sim_c.economy.add_contract_bonus_scrap(float(set_1.get("bonus_scrap", 0.0)))
	_assert(
		bool(obs_1.get("completed", false))
		and bool(set_1.get("settled", false))
		and is_equal_approx(float(set_1.get("bonus_scrap", 0.0)), 1000.0),
		"(i2) Attempt 1 settled cleanly for floor(10000 * 0.10) = 1000 Scrap"
	)
	_assert(SaveManagerScript.save_game(sim_c, null), "(i2) Save S1 (1 completed contract) succeeds")

	# Attempt 2: Thermal Shock settled -> rotates S1 into .bak1
	sim_c.stage_number = 3
	var ts_ctx: Dictionary = {
		"has_live_turret": false,
		"turret_fired_seen": false,
		"has_parry": true,
		"fire_unlocked": true,
		"frost_unlocked": true,
		"called_shot_target": {},
	}
	sim_c.contracts.begin_stage_attempt(3, 202, ts_ctx)
	var aid_2: String = sim_c.contracts.active_attempt_id
	_assert(sim_c.contracts.accept_offer(ContractStateScript.ID_THERMAL_SHOCK), "(i2) Accepted Thermal Shock on attempt 2")
	sim_c.contracts.observe_event({"type": "reaction", "reaction": "THERMAL_SHOCK", "source": "crew"})
	var set_2: Dictionary = sim_c.contracts.settle_on_stage_clear(25000.0)
	sim_c.economy.add_contract_bonus_scrap(float(set_2.get("bonus_scrap", 0.0)))
	_assert(
		bool(set_2.get("settled", false)) and is_equal_approx(float(set_2.get("bonus_scrap", 0.0)), 2500.0),
		"(i2) Attempt 2 settled cleanly for 2500 Scrap"
	)
	_assert(SaveManagerScript.save_game(sim_c, null), "(i2) Save S2 (2 completed contracts) rotates S1 -> .bak1")

	# Reload primary (S2) and verify persistence + replay prevention
	var sim_reloaded := MockSim.new()
	var res_rel: Dictionary = SaveManagerScript.load_game(sim_reloaded, null)
	_assert(
		bool(res_rel.get("loaded", false))
		and sim_reloaded.contracts.lifetime_completed == 2
		and is_equal_approx(sim_reloaded.contracts.lifetime_bonus_scrap, 3500.0)
		and int(sim_reloaded.contracts.completed_by_id.get(ContractStateScript.ID_RETURN_TO_SENDER, 0)) == 1
		and int(sim_reloaded.contracts.completed_by_id.get(ContractStateScript.ID_THERMAL_SHOCK, 0)) == 1
		and sim_reloaded.contracts.settled_attempt_ids.has(aid_1)
		and sim_reloaded.contracts.settled_attempt_ids.has(aid_2)
		and sim_reloaded.contracts.last_settled_attempt_id == aid_2
		and sim_reloaded.contracts.attempt_seq == 2
		and is_equal_approx(float(sim_reloaded.economy.ledger.get_account("scrap").source_breakdown.get("contracts", 0.0)), 3500.0),
		"(i2) Completed totals, settled_attempt_ids & ledger contracts source survive save -> reload"
	)

	# Attempt duplicate settlement replay on both saved attempt IDs
	sim_reloaded.contracts.active_attempt_id = aid_1
	sim_reloaded.contracts.active_contract_id = ContractStateScript.ID_RETURN_TO_SENDER
	sim_reloaded.contracts.status = ContractStateScript.STATUS_COMPLETED_PENDING_CLEAR
	var dup_1: Dictionary = sim_reloaded.contracts.settle_on_stage_clear(10000.0)
	sim_reloaded.contracts.active_attempt_id = aid_2
	sim_reloaded.contracts.active_contract_id = ContractStateScript.ID_THERMAL_SHOCK
	sim_reloaded.contracts.status = ContractStateScript.STATUS_COMPLETED_PENDING_CLEAR
	var dup_2: Dictionary = sim_reloaded.contracts.settle_on_stage_clear(25000.0)
	_assert(
		not bool(dup_1.get("settled", true))
		and is_equal_approx(float(dup_1.get("bonus_scrap", -1.0)), 0.0)
		and not bool(dup_2.get("settled", true))
		and is_equal_approx(float(dup_2.get("bonus_scrap", -1.0)), 0.0)
		and sim_reloaded.contracts.lifetime_completed == 2
		and is_equal_approx(sim_reloaded.contracts.lifetime_bonus_scrap, 3500.0),
		"(i2) Duplicate settlement replay strictly blocked for already-settled attempt IDs after reload"
	)

	# Corrupt primary -> rollback recovery from .bak1 (S1) preserves settled_attempt_ids & blocks replay!
	_write_text(TEST_SAVE_PATH, "{CORRUPTED_ROLLBACK_TEST")
	var sim_rb := MockSim.new()
	var res_rb: Dictionary = SaveManagerScript.load_game(sim_rb, null)
	_assert(
		bool(res_rb.get("loaded", false))
		and bool(res_rb.get("recovered_from_backup", false))
		and int(res_rb.get("backup_slot", 0)) == 1
		and sim_rb.contracts.lifetime_completed == 1
		and is_equal_approx(sim_rb.contracts.lifetime_bonus_scrap, 1000.0)
		and sim_rb.contracts.settled_attempt_ids.has(aid_1),
		"(i2) Rollback to .bak1 preserves completed contract totals & settled_attempt_ids"
	)
	sim_rb.contracts.active_attempt_id = aid_1
	sim_rb.contracts.active_contract_id = ContractStateScript.ID_RETURN_TO_SENDER
	sim_rb.contracts.status = ContractStateScript.STATUS_COMPLETED_PENDING_CLEAR
	var dup_rb: Dictionary = sim_rb.contracts.settle_on_stage_clear(10000.0)
	_assert(
		not bool(dup_rb.get("settled", true))
		and is_equal_approx(float(dup_rb.get("bonus_scrap", -1.0)), 0.0)
		and sim_rb.contracts.lifetime_completed == 1,
		"(i2) Rollback from .bak1 still blocks duplicate settlement on attempt 1"
	)

	# --- (i3) Unfinished active/pending objectives cancel cleanly on reload & start with fresh offer ---
	_reset_isolated()
	var sim_u := MockSim.new()
	sim_u.economy.scrap = 12000.0
	sim_u.economy.lifetime_scrap = 12000.0
	# First settle 1 contract so we also verify earned totals survive unfinished cancellation
	sim_u.contracts.begin_stage_attempt(1, 11, turret_ctx)
	sim_u.contracts.accept_offer(ContractStateScript.ID_RETURN_TO_SENDER)
	sim_u.contracts.observe_event({"type": "hazard_parried", "source": "player"})
	sim_u.contracts.settle_on_stage_clear(8000.0) # 800 bonus

	# Now start attempt 2 and leave it ACCEPTED (unfinished 0/1)
	sim_u.contracts.begin_stage_attempt(2, 22, turret_ctx)
	sim_u.contracts.accept_offer(ContractStateScript.ID_RETURN_TO_SENDER)
	_assert(sim_u.contracts.status == ContractStateScript.STATUS_ACCEPTED, "(i3) Pre-save attempt 2 is active (accepted)")
	SaveManagerScript.save_game(sim_u, null)

	var sim_u_rel1 := MockSim.new()
	SaveManagerScript.load_game(sim_u_rel1, null)
	var settle_after_cancel1: Dictionary = sim_u_rel1.contracts.settle_on_stage_clear(10000.0)
	_assert(
		sim_u_rel1.contracts.status == ContractStateScript.STATUS_NONE
		and sim_u_rel1.contracts.active_contract_id.is_empty()
		and sim_u_rel1.contracts.active_attempt_id.is_empty()
		and sim_u_rel1.contracts.progress == 0
		and not bool(settle_after_cancel1.get("settled", true))
		and sim_u_rel1.contracts.lifetime_completed == 1
		and is_equal_approx(sim_u_rel1.contracts.lifetime_bonus_scrap, 800.0),
		"(i3) Unfinished ACCEPTED contract cancels cleanly on reload while preserving earned totals"
	)
	sim_u_rel1.contracts.begin_stage_attempt(2, 23, turret_ctx)
	_assert(
		sim_u_rel1.contracts.status == ContractStateScript.STATUS_OFFERED
		and not sim_u_rel1.contracts.offers.is_empty()
		and sim_u_rel1.contracts.attempt_seq == 3,
		"(i3) Fresh offer generated cleanly after unfinished ACCEPTED reload (attempt_seq incremented)"
	)

	# Now leave attempt in COMPLETED_PENDING_CLEAR (unsettled!) -> reload must cancel it
	sim_u_rel1.contracts.accept_offer(ContractStateScript.ID_RETURN_TO_SENDER)
	sim_u_rel1.contracts.observe_event({"type": "hazard_parried", "source": "player"})
	_assert(
		sim_u_rel1.contracts.status == ContractStateScript.STATUS_COMPLETED_PENDING_CLEAR,
		"(i3) Pre-save attempt 3 is completed_pending_clear (unsettled)"
	)
	SaveManagerScript.save_game(sim_u_rel1, null)

	var sim_u_rel2 := MockSim.new()
	SaveManagerScript.load_game(sim_u_rel2, null)
	var settle_after_cancel2: Dictionary = sim_u_rel2.contracts.settle_on_stage_clear(10000.0)
	_assert(
		sim_u_rel2.contracts.status == ContractStateScript.STATUS_NONE
		and sim_u_rel2.contracts.active_contract_id.is_empty()
		and sim_u_rel2.contracts.progress == 0
		and not bool(settle_after_cancel2.get("settled", true))
		and sim_u_rel2.contracts.lifetime_completed == 1
		and is_equal_approx(sim_u_rel2.contracts.lifetime_bonus_scrap, 800.0),
		"(i3) Unsettled COMPLETED_PENDING_CLEAR objective cancels cleanly on reload (0 payout)"
	)
	sim_u_rel2.contracts.begin_stage_attempt(2, 24, turret_ctx)
	_assert(
		sim_u_rel2.contracts.status == ContractStateScript.STATUS_OFFERED
		and not sim_u_rel2.contracts.offers.is_empty(),
		"(i3) Fresh offer generated cleanly after unsettled pending reload"
	)

	# Verify hide_contract_offers = true persists and suppresses offers cleanly
	sim_u_rel2.economy.hide_contract_offers = true
	sim_u_rel2.contracts.configure_flags(true, true)
	SaveManagerScript.save_game(sim_u_rel2, null)
	var sim_hide := MockSim.new()
	SaveManagerScript.load_game(sim_hide, null)
	sim_hide.contracts.begin_stage_attempt(2, 25, turret_ctx)
	_assert(
		sim_hide.economy.hide_contract_offers
		and sim_hide.contracts.hide_contract_offers
		and sim_hide.contracts.status == ContractStateScript.STATUS_NONE
		and sim_hide.contracts.offers.is_empty(),
		"(i3) hide_contract_offers=true persists across reload and suppresses fresh offers"
	)

	# --- (i4) Corrupted / wrong-type contract fields sanitize safely without crashing ---
	_reset_isolated()
	var base_econ: Dictionary = pre_m3_sim.economy.to_dict()

	# Case i4a: top-level "contracts" is a wrong type (String / Array)
	var bad_type_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 2,
		"material_tier": 1,
		"high_score": 500,
		"economy": base_econ,
		"contracts": "CORRUPT_NOT_A_DICT",
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(bad_type_payload, now_i), "", true))
	var sim_bad1 := MockSim.new()
	var res_bad1: Dictionary = SaveManagerScript.load_game(sim_bad1, null)
	_assert(
		bool(res_bad1.get("loaded", false))
		and sim_bad1.contracts.status == ContractStateScript.STATUS_NONE
		and sim_bad1.contracts.lifetime_completed == 0,
		"(i4a) Wrong-type top-level contracts field (String) ignored safely without crash"
	)

	# Case i4b: toxic dict fields (negative ints, NaN/Inf floats, wrong nested types, injected active status)
	var toxic_contracts: Dictionary = {
		"contracts_enabled": true,
		"hide_contract_offers": false,
		"attempt_seq": -50,
		"turret_contract_ever_offered": 1,
		"lifetime_completed": -99,
		"lifetime_bonus_scrap": "NaN",
		"completed_by_id": ["wrong", "type"],
		"last_settled_attempt_id": 999999,
		"last_settled_contract_id": null,
		"last_settled_bonus_scrap": "-Inf",
		"settled_attempt_ids": "not_an_array",
		"status": "completed_pending_clear",
		"active_contract_id": "return_to_sender",
		"progress": 999,
	}
	var toxic_c_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 2,
		"material_tier": 1,
		"high_score": 500,
		"economy": base_econ,
		"contracts": toxic_contracts,
	}
	var toxic_c_env: Dictionary = {
		"envelope_version": 1,
		"sha256": SaveManagerScript.compute_payload_sha256(toxic_c_payload),
		"saved_at_unix": now_i,
		"payload": SaveManagerScript._canonicalize_for_hash(toxic_c_payload),
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(toxic_c_env, "", true))
	var sim_bad2 := MockSim.new()
	var res_bad2: Dictionary = SaveManagerScript.load_game(sim_bad2, null)
	_assert(
		bool(res_bad2.get("loaded", false))
		and sim_bad2.contracts.attempt_seq == 0
		and sim_bad2.contracts.lifetime_completed == 0
		and not is_nan(sim_bad2.contracts.lifetime_bonus_scrap)
		and not is_inf(sim_bad2.contracts.lifetime_bonus_scrap)
		and is_equal_approx(sim_bad2.contracts.lifetime_bonus_scrap, 0.0)
		and not is_nan(sim_bad2.contracts.last_settled_bonus_scrap)
		and not is_inf(sim_bad2.contracts.last_settled_bonus_scrap)
		and is_equal_approx(sim_bad2.contracts.last_settled_bonus_scrap, 0.0)
		and sim_bad2.contracts.completed_by_id.is_empty()
		and sim_bad2.contracts.status == ContractStateScript.STATUS_NONE
		and sim_bad2.contracts.active_contract_id.is_empty()
		and sim_bad2.contracts.progress == 0,
		"(i4b) Toxic contract fields (NaN/Inf/negatives/wrong nested types/injected status) sanitized safely"
	)

	# Case i4c: mixed valid/invalid completed_by_id + oversized/duplicate settled_attempt_ids
	var huge_sids: Array = ["", "   ", "dup_attempt", "dup_attempt"]
	for idx: int in range(80):
		huge_sids.append("attempt_%d_%s" % [idx, "x".repeat(80)])
	var mixed_contracts: Dictionary = {
		"contracts_enabled": true,
		"hide_contract_offers": false,
		"attempt_seq": 12,
		"lifetime_completed": 3,
		"lifetime_bonus_scrap": "Inf",
		"completed_by_id": {
			"return_to_sender": -5,
			"thermal_shock": "NaN",
			"called_shot": 3,
		},
		"last_settled_attempt_id": "dup_attempt",
		"last_settled_contract_id": "called_shot",
		"last_settled_bonus_scrap": -250.0,
		"settled_attempt_ids": huge_sids,
	}
	var mixed_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 2,
		"material_tier": 1,
		"high_score": 500,
		"economy": base_econ,
		"contracts": mixed_contracts,
	}
	var mixed_env: Dictionary = {
		"envelope_version": 1,
		"sha256": SaveManagerScript.compute_payload_sha256(mixed_payload),
		"saved_at_unix": now_i,
		"payload": SaveManagerScript._canonicalize_for_hash(mixed_payload),
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(mixed_env, "", true))
	var sim_bad3 := MockSim.new()
	var res_bad3: Dictionary = SaveManagerScript.load_game(sim_bad3, null)
	var max_sid_len: int = 0
	for sid: String in sim_bad3.contracts.settled_attempt_ids:
		max_sid_len = maxi(max_sid_len, sid.length())
	_assert(
		bool(res_bad3.get("loaded", false))
		and sim_bad3.contracts.attempt_seq == 12
		and sim_bad3.contracts.lifetime_completed == 3
		and is_equal_approx(sim_bad3.contracts.lifetime_bonus_scrap, 0.0)
		and is_equal_approx(sim_bad3.contracts.last_settled_bonus_scrap, 0.0)
		and int(sim_bad3.contracts.completed_by_id.get("return_to_sender", 0)) == 0
		and int(sim_bad3.contracts.completed_by_id.get("thermal_shock", 0)) == 0
		and int(sim_bad3.contracts.completed_by_id.get("called_shot", 0)) == 3
		and sim_bad3.contracts.settled_attempt_ids.size() <= ContractStateScript.MAX_SETTLED_HISTORY
		and sim_bad3.contracts.settled_attempt_ids.has("dup_attempt")
		and max_sid_len <= 64,
		"(i4c) Mixed completed_by_id & oversized/duplicate settled_attempt_ids clamped, deduplicated & bounded (<=64)"
	)


# ==============================================================================
# (j) Milestone 4 SHA-256 Save Export/Import, Backup Rotation & Field Sanitization
# ==============================================================================
func _test_j_milestone4_export_import_and_sanitization() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())

	# --- (j1) Export + Non-Mutating Validate Preview (including wrapped clipboard paste) ---
	var sim_a := MockSim.new()
	sim_a.stage_number = 5
	sim_a.material_tier = 2
	sim_a.high_score = 99000
	sim_a.economy.scrap = 123456.0
	sim_a.economy.run_scrap = 123456.0
	sim_a.economy.lifetime_scrap = 555555.0
	sim_a.economy.total_ascensions = 2
	sim_a.economy.ledger.grant_raw("permits", 2.0, "ascension")
	sim_a.economy.total_permits_earned = 2
	sim_a.economy.stage_records = {
		"1": {"best_sec": 24.5, "last_sec": 26.0, "clears": 3},
		"2": {"best_sec": 41.2, "last_sec": 45.0, "clears": 4},
	}
	sim_a.economy.avg_clear_sec = 32.85
	sim_a.economy.total_clears_timed = 7
	sim_a.economy.ledger.best_scrap_per_sec = 4820.5
	var trails_a: Array[String] = ["default", "neon_plasma", "void_starlight"]
	sim_a.economy.unlocked_trails = trails_a
	sim_a.economy.cosmetic_trail_id = "void_starlight"
	sim_a.economy.damage_number_density = 2
	sim_a.economy.camera_shake_scale = 0.65
	sim_a.economy.colorblind_mode = true
	sim_a.economy.cinematics_enabled = false

	var exported_sim: String = SaveManagerScript.export_from_sim(sim_a)
	_assert(
		exported_sim.begins_with(SaveManagerScript.EXPORT_PREFIX) and exported_sim.length() > 80,
		"(j1) export_from_sim produces portable VS1:<base64> string"
	)
	_assert(SaveManagerScript.export_save_string({}).is_empty(), "(j1) export_save_string rejects empty payload")

	var econ_a: Dictionary = sim_a.economy.to_dict()
	econ_a["ledger"]["bucket_rates"] = {"manual": 1200.0, "crew": 2400.0, "elemental": 900.0, "contracts": 320.5}
	var payload_a: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i - 10),
		"stage_number": 5,
		"material_tier": 2,
		"high_score": 99000,
		"economy": econ_a,
		"settings": {
			"damage_number_density": 2,
			"camera_shake_scale": 0.65,
			"colorblind_mode": true,
			"cinematics_enabled": false,
		},
	}
	var exported: String = SaveManagerScript.export_save_string(payload_a)
	var wrapped_env: Dictionary = SaveManagerScript.wrap_envelope(payload_a, now_i - 10)
	var exported_env: String = SaveManagerScript.export_save_string(wrapped_env)
	_assert(
		exported.begins_with("VS1:") and exported_env.begins_with("VS1:"),
		"(j1) export_save_string accepts both raw payload and pre-wrapped envelope"
	)

	# Whitespace-wrapped clipboard paste validates cleanly WITHOUT mutating disk
	var wrapped_paste: String = exported.substr(0, 44) + "\n  " + exported.substr(44, 44) + "\r\n" + exported.substr(88)
	var val_ok: Dictionary = SaveManagerScript.validate_import_string(wrapped_paste)
	var prev: Dictionary = val_ok.get("preview", {}) as Dictionary
	_assert(
		bool(val_ok.get("valid", false))
		and str(val_ok.get("reason", "")) == "ok"
		and int(prev.get("stage_number", 0)) == 5
		and int(prev.get("total_ascensions", 0)) == 2
		and is_equal_approx(float(prev.get("lifetime_scrap", 0.0)), 555555.0)
		and is_equal_approx(float(prev.get("best_scrap_per_sec", 0.0)), 4820.5)
		and str(prev.get("cosmetic_trail_id", "")) == "void_starlight"
		and not FileAccess.file_exists(TEST_SAVE_PATH)
		and not FileAccess.file_exists(SaveManagerScript.get_backup_path(1)),
		"(j1) validate_import_string verifies SHA-256, returns rich preview & is strictly non-mutating"
	)

	# --- (j2) Tampered / Malformed VS1: Rejection with ZERO Side Effects ---
	_assert(not bool(SaveManagerScript.validate_import_string("").get("valid", true)), "(j2) Rejects empty import string")
	_assert(not bool(SaveManagerScript.validate_import_string("BAD:abc123").get("valid", true)), "(j2) Rejects invalid export prefix")
	_assert(not bool(SaveManagerScript.validate_import_string("VS1:!!!not_base64!!!").get("valid", true)), "(j2) Rejects malformed Base64")
	_assert(
		not bool(SaveManagerScript.validate_import_string('{"schema":2,"economy":{"scrap":999}}').get("valid", true)),
		"(j2) Rejects un-enveloped raw JSON import"
	)

	var raw_json_str: String = Marshalls.base64_to_raw(exported.substr(4)).get_string_from_utf8()
	var tampered_json: String = raw_json_str.replace("123456.0", "99999999.0")
	var tampered_export: String = "VS1:" + Marshalls.raw_to_base64(tampered_json.to_utf8_buffer())
	var val_tampered: Dictionary = SaveManagerScript.validate_import_string(tampered_export)
	_assert(
		not bool(val_tampered.get("valid", true)) and str(val_tampered.get("reason", "")) == "sha256_mismatch",
		"(j2) Tampered VS1: payload rejected with reason=sha256_mismatch"
	)

	# Seed an existing local save and prove rejected import produces ZERO disk/backup/cloud side effects
	var sim_orig := MockSim.new()
	sim_orig.stage_number = 2
	sim_orig.economy.scrap = 7777.0
	sim_orig.economy.lifetime_scrap = 7777.0
	_assert(SaveManagerScript.save_game(sim_orig, null), "(j2) Seeded existing primary save (scrap=7777)")

	var sb: Node = SteamBridgeScript.new()
	var mock_cloud: Dictionary = {}
	sb.call("set_test_cloud_store", mock_cloud)
	var bad_imp: Dictionary = SaveManagerScript.import_save_string(tampered_export, sb)
	_assert(
		not bool(bad_imp.get("ok", true))
		and not bool(bad_imp.get("backed_up", true))
		and is_equal_approx(_read_saved_scrap(TEST_SAVE_PATH), 7777.0)
		and not FileAccess.file_exists(SaveManagerScript.get_backup_path(1))
		and mock_cloud.is_empty(),
		"(j2) Tampered VS1: import fails with zero side effects on primary, .bak1, and Steam Cloud"
	)

	# --- (j3) Atomic import_save_string() rotates existing save -> .bak1 & syncs cloud ---
	var imp_ok: Dictionary = SaveManagerScript.import_save_string(exported, sb)
	_assert(
		bool(imp_ok.get("ok", false))
		and bool(imp_ok.get("backed_up", false))
		and FileAccess.file_exists(SaveManagerScript.get_backup_path(1))
		and not FileAccess.file_exists(SaveManagerScript.get_tmp_path())
		and is_equal_approx(_read_saved_scrap(SaveManagerScript.get_backup_path(1)), 7777.0)
		and is_equal_approx(_read_saved_scrap(TEST_SAVE_PATH), 123456.0)
		and mock_cloud.has(SaveManagerScript.SAVE_FILENAME),
		"(j3) import_save_string rotates existing save (7777) -> .bak1, atomically writes imported save (123456) & syncs cloud"
	)

	var sim_after := MockSim.new()
	var load_after: Dictionary = SaveManagerScript.load_game(sim_after, sb)
	var loaded_cfg: Dictionary = load_after.get("settings", {}) as Dictionary
	var sr1: Dictionary = sim_after.economy.stage_records.get("1", {}) as Dictionary
	var sr2: Dictionary = sim_after.economy.stage_records.get("2", {}) as Dictionary
	_assert(
		bool(load_after.get("loaded", false))
		and is_equal_approx(sim_after.economy.scrap, 123456.0)
		and sim_after.stage_number == 5
		and is_equal_approx(float(sr1.get("best_sec", 0.0)), 24.5)
		and is_equal_approx(float(sr2.get("best_sec", 0.0)), 41.2)
		and int(sr2.get("clears", 0)) == 4
		and is_equal_approx(sim_after.economy.avg_clear_sec, 32.85)
		and sim_after.economy.total_clears_timed == 7
		and is_equal_approx(sim_after.economy.ledger.best_scrap_per_sec, 4820.5)
		and sim_after.economy.cosmetic_trail_id == "void_starlight"
		and sim_after.economy.unlocked_trails.has("neon_plasma")
		and sim_after.economy.unlocked_trails.has("void_starlight")
		and int(loaded_cfg.get("damage_number_density", -1)) == 2
		and is_equal_approx(float(loaded_cfg.get("camera_shake_scale", -1.0)), 0.65)
		and bool(loaded_cfg.get("colorblind_mode", false)) == true
		and bool(loaded_cfg.get("cinematics_enabled", true)) == false,
		"(j3) Post-import load_game restores full M4 EconomyState, stage_records, trails, peak rate & settings"
	)

	var re_exported: String = SaveManagerScript.export_current_save()
	_assert(
		re_exported.begins_with("VS1:") and bool(SaveManagerScript.validate_import_string(re_exported).get("valid", false)),
		"(j3) export_current_save() round-trips cleanly through SHA-256 validation"
	)

	# --- (j4) Pre-M4 v2 Backward Compatibility (no M4 keys in payload/economy) ---
	_reset_isolated()
	mock_cloud.clear()
	var pre_m4_econ: Dictionary = sim_orig.economy.to_dict()
	for m4_k: String in ["stage_records", "avg_clear_sec", "total_clears_timed", "best_scrap_per_sec", "cosmetic_trail_id", "unlocked_trails", "settings"]:
		pre_m4_econ.erase(m4_k)
	var pre_m4_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 3,
		"material_tier": 1,
		"high_score": 4500,
		"economy": pre_m4_econ,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_m4_payload, now_i), "", true))

	var sim_pre_m4 := MockSim.new()
	var res_pre_m4: Dictionary = SaveManagerScript.load_game(sim_pre_m4, null)
	var pre_cfg: Dictionary = res_pre_m4.get("settings", {}) as Dictionary
	_assert(
		bool(res_pre_m4.get("loaded", false))
		and int(res_pre_m4.get("schema", 0)) == 2
		and not bool(res_pre_m4.get("migrated_from_v1", true))
		and sim_pre_m4.economy.stage_records.is_empty()
		and is_equal_approx(sim_pre_m4.economy.avg_clear_sec, 0.0)
		and sim_pre_m4.economy.total_clears_timed == 0
		and sim_pre_m4.economy.cosmetic_trail_id == "default"
		and sim_pre_m4.economy.unlocked_trails == ["default"]
		and int(pre_cfg.get("damage_number_density", -1)) == 1
		and is_equal_approx(float(pre_cfg.get("camera_shake_scale", -1.0)), 1.0)
		and bool(pre_cfg.get("colorblind_mode", true)) == false
		and bool(pre_cfg.get("cinematics_enabled", false)) == true,
		"(j4) Pre-M4 v2 save (missing all M4 keys) loads cleanly with safe M4 defaults"
	)

	# --- (j5) Toxic Milestone 4 Field & Settings Sanitization ---
	var toxic_m4_econ: Dictionary = sim_orig.economy.to_dict()
	toxic_m4_econ["stage_records"] = {
		"-1": 10.0,
		"1": "NaN",
		"2": -5.0,
		"3": 9999999.0,
		"4": {"best_sec": "Inf", "last_sec": -10.0, "clears": -3},
		"5": 18.25,
	}
	toxic_m4_econ["avg_clear_sec"] = "NaN"
	toxic_m4_econ["total_clears_timed"] = -42
	toxic_m4_econ["best_scrap_per_sec"] = "-Inf"
	toxic_m4_econ["cosmetic_trail_id"] = "hacked_rainbow_exploit"
	toxic_m4_econ["unlocked_trails"] = ["hacked", "prismatic", "prismatic", 123]
	var toxic_m4_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"economy": toxic_m4_econ,
		"settings": {
			"damage_number_density": 99,
			"camera_shake_scale": "NaN",
			"colorblind_mode": 0,
			"cinematics_enabled": 1,
		},
	}
	var toxic_exp: String = SaveManagerScript.export_save_string(toxic_m4_payload)
	var toxic_val: Dictionary = SaveManagerScript.validate_import_string(toxic_exp)
	var tp: Dictionary = toxic_val.get("payload", {}) as Dictionary
	var ts_dict: Dictionary = tp.get("settings", {}) as Dictionary
	var t_sr: Dictionary = tp.get("stage_records", {}) as Dictionary
	_assert(
		bool(toxic_val.get("valid", false))
		and not t_sr.has("-1")
		and not t_sr.has("1")
		and not t_sr.has("2")
		and not t_sr.has("4")
		and is_equal_approx(float(t_sr.get("3", 0.0)), 86400.0)
		and is_equal_approx(float(t_sr.get("5", 0.0)), 18.25)
		and is_equal_approx(float(tp.get("avg_clear_sec", -1.0)), 0.0)
		and int(tp.get("total_clears_timed", -1)) == 0
		and is_equal_approx(float(tp.get("best_scrap_per_sec", -1.0)), 0.0)
		and str(tp.get("cosmetic_trail_id", "")) == "default"
		and (tp.get("unlocked_trails", []) as Array) == ["default", "prismatic"]
		and int(ts_dict.get("damage_number_density", -1)) == 2
		and is_equal_approx(float(ts_dict.get("camera_shake_scale", -1.0)), 1.0)
		and bool(ts_dict.get("colorblind_mode", true)) == false
		and bool(ts_dict.get("cinematics_enabled", false)) == true,
		"(j5) Toxic M4 fields (NaN/Inf/negatives/overflow stage_records/unknown trails/bad settings) sanitized cleanly"
	)

	# Also verify negative camera_shake_scale clamps to 0.0 and string density ("off"/"full") maps cleanly
	var edge_settings_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"economy": pre_m4_econ,
		"settings": {
			"damage_number_density": "off",
			"camera_shake_scale": -0.75,
			"colorblind_mode": true,
			"cinematics_enabled": false,
		},
	}
	var edge_val: Dictionary = SaveManagerScript.validate_import_string(SaveManagerScript.export_save_string(edge_settings_payload))
	var edge_cfg: Dictionary = (edge_val.get("payload", {}) as Dictionary).get("settings", {}) as Dictionary
	_assert(
		bool(edge_val.get("valid", false))
		and int(edge_cfg.get("damage_number_density", -1)) == 0
		and is_equal_approx(float(edge_cfg.get("camera_shake_scale", -1.0)), 0.0)
		and bool(edge_cfg.get("colorblind_mode", false)) == true
		and bool(edge_cfg.get("cinematics_enabled", true)) == false,
		"(j5) Edge settings sanitized cleanly (density='off'->0, negative shake->0.0)"
	)

	sb.call("clear_test_cloud_store")
	sb.free()


# ==============================================================================
# (k) Milestone 5 Projectile Evolution Trees Persistence & Sanitization
# ==============================================================================
func _test_k_milestone5_evolutions_save_hardening() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())

	# --- (k1) Full M5 evolution save -> export/import -> disk round-trip across all 5 trees ---
	var sim_m5 := MockSim.new()
	sim_m5.stage_number = 6
	sim_m5.economy.scrap = 88000.0
	sim_m5.economy.lifetime_scrap = 500000.0
	var econ_m5: Dictionary = sim_m5.economy.to_dict()
	econ_m5["evolutions_unlocked"] = [
		"std_steel_ball",
		"std_wrecking_ball",
		"fire_napalm",
		"fire_explosive",
		"fire_supernova",
		"frost_icicle",
		"volt_chain",
		"poison_corrosive_acid",
	]
	econ_m5["active_evolutions"] = {
		"0": "std_wrecking_ball",
		"1": "fire_supernova",
		"2": "frost_icicle",
		"3": "volt_chain",
		"4": "poison_corrosive_acid",
	}
	var payload_m5: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 6,
		"material_tier": 2,
		"high_score": 55000,
		"economy": econ_m5,
	}

	var exp_m5: String = SaveManagerScript.export_save_string(payload_m5)
	var imp_m5: Dictionary = SaveManagerScript.import_save_string(exp_m5, null)
	_assert(
		bool(imp_m5.get("ok", false)) and FileAccess.file_exists(TEST_SAVE_PATH),
		"(k1) Milestone 5 evolution payload exports & imports atomically"
	)

	var verified_m5: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	var vp_m5: Dictionary = verified_m5.get("payload", {}) as Dictionary
	var ve_m5: Dictionary = vp_m5.get("economy", {}) as Dictionary
	var ul_m5: Array = ve_m5.get("evolutions_unlocked", []) as Array
	var act_m5: Dictionary = ve_m5.get("active_evolutions", {}) as Dictionary
	_assert(
		bool(verified_m5.get("valid", false))
		and ul_m5.size() == 8
		and ul_m5.has("std_wrecking_ball")
		and ul_m5.has("fire_supernova")
		and ul_m5.has("poison_corrosive_acid")
		and str(act_m5.get("0", "")) == "std_wrecking_ball"
		and str(act_m5.get("1", "")) == "fire_supernova"
		and str(act_m5.get("2", "")) == "frost_icicle"
		and str(act_m5.get("3", "")) == "volt_chain"
		and str(act_m5.get("4", "")) == "poison_corrosive_acid",
		"(k1) All 5 evolution trees & dual-branch fire unlocks survive SHA-256 disk round-trip"
	)

	var sim_m5_load := MockSim.new()
	var load_m5: Dictionary = SaveManagerScript.load_game(sim_m5_load, null)
	_assert(
		bool(load_m5.get("loaded", false)) and is_equal_approx(sim_m5_load.economy.scrap, 88000.0),
		"(k1) load_game restores M5 save cleanly into EconomyState"
	)
	if "evolutions_unlocked" in sim_m5_load.economy and "active_evolutions" in sim_m5_load.economy:
		var live_ul: Array = sim_m5_load.economy.get("evolutions_unlocked") as Array
		var live_act: Dictionary = sim_m5_load.economy.get("active_evolutions") as Dictionary
		_assert(
			live_ul.size() == 8
			and str(live_act.get("1", "")) == "fire_supernova"
			and str(live_act.get("4", "")) == "poison_corrosive_acid",
			"(k1) Live EconomyState preserves M5 evolutions_unlocked & active_evolutions across load"
		)

	# --- (k2) Pre-M5 v2 backward compatibility (missing evolutions_unlocked & active_evolutions) ---
	_reset_isolated()
	var pre_m5_econ: Dictionary = sim_m5.economy.to_dict()
	pre_m5_econ.erase("evolutions_unlocked")
	pre_m5_econ.erase("active_evolutions")
	var pre_m5_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 4,
		"material_tier": 1,
		"high_score": 12000,
		"economy": pre_m5_econ,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_m5_payload, now_i), "", true))

	var pre_m5_v: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	var pre_m5_p: Dictionary = pre_m5_v.get("payload", {}) as Dictionary
	var pre_m5_e: Dictionary = pre_m5_p.get("economy", {}) as Dictionary
	var sim_pre_m5 := MockSim.new()
	var res_pre_m5: Dictionary = SaveManagerScript.load_game(sim_pre_m5, null)
	_assert(
		bool(pre_m5_v.get("valid", false))
		and bool(res_pre_m5.get("loaded", false))
		and (pre_m5_e.get("evolutions_unlocked", ["bad"]) as Array).is_empty()
		and (pre_m5_e.get("active_evolutions", {"bad": 1}) as Dictionary).is_empty(),
		"(k2) Pre-M5 v2 save (omitting evolution keys) loads cleanly with safe empty defaults"
	)

	# --- (k3) Toxic / wrong-type / locked / cross-element evolution sanitization ---
	_reset_isolated()
	var wrong_type_econ: Dictionary = pre_m5_econ.duplicate(true)
	wrong_type_econ["evolutions_unlocked"] = "CORRUPT_STRING_NOT_ARRAY"
	wrong_type_econ["active_evolutions"] = ["CORRUPT_ARRAY_NOT_DICT"]
	var wrong_type_p: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"economy": wrong_type_econ,
	}
	var wt_val: Dictionary = SaveManagerScript.validate_import_string(SaveManagerScript.export_save_string(wrong_type_p))
	var wt_e: Dictionary = (wt_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	_assert(
		bool(wt_val.get("valid", false))
		and (wt_e.get("evolutions_unlocked", ["bad"]) as Array).is_empty()
		and (wt_e.get("active_evolutions", {"bad": 1}) as Dictionary).is_empty(),
		"(k3a) Wrong-type evolutions_unlocked (String) & active_evolutions (Array) sanitize to empty safely"
	)

	var toxic_evo_econ: Dictionary = pre_m5_econ.duplicate(true)
	toxic_evo_econ["evolutions_unlocked"] = [
		" FIRE_NAPALM ",
		"fire_napalm",
		"frost_icicle",
		"hacked_nuke_9000",
		"",
		null,
		12345,
	]
	toxic_evo_econ["active_evolutions"] = {
		"1": "fire_napalm",       # valid & unlocked & matching element 1
		"2": " FROST_ICICLE ",    # valid & unlocked & matching element 2 (whitespace/case normalized)
		"3": "volt_thunder_god",  # valid ID & element 3, but NOT unlocked -> MUST be rejected!
		"0": "fire_napalm",       # cross-element mismatch (fire in standard slot) -> MUST be rejected!
		"4": "hacked_acid",       # unknown ID -> MUST be rejected!
		"99": "fire_napalm",      # invalid element slot -> MUST be rejected!
		"-1": "std_steel_ball",   # negative element slot -> MUST be rejected!
		"abc": "fire_napalm",     # non-numeric slot -> MUST be rejected!
	}
	var toxic_evo_p: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"economy": toxic_evo_econ,
	}
	var toxic_evo_val: Dictionary = SaveManagerScript.validate_import_string(SaveManagerScript.export_save_string(toxic_evo_p))
	var te_e: Dictionary = (toxic_evo_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var te_ul: Array = te_e.get("evolutions_unlocked", []) as Array
	var te_act: Dictionary = te_e.get("active_evolutions", {}) as Dictionary
	_assert(
		bool(toxic_evo_val.get("valid", false))
		and te_ul == ["fire_napalm", "frost_icicle"]
		and te_act.size() == 2
		and str(te_act.get("1", "")) == "fire_napalm"
		and str(te_act.get("2", "")) == "frost_icicle"
		and not te_act.has("3")
		and not te_act.has("0")
		and not te_act.has("4")
		and not te_act.has("99")
		and not te_act.has("-1")
		and not te_act.has("abc"),
		"(k3b) Toxic evolutions deduplicated & allowlisted; locked/cross-element/bad-slot active evolutions rejected"
	)


# ==============================================================================
# (l) Milestone 6 Boss Megastructures Persistence & Sanitization
# ==============================================================================
func _test_l_milestone6_bosses_save_hardening() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())

	# --- (l1) Full M6 boss save -> export/import -> SHA-256 disk round-trip ---
	var sim_m6 := MockSim.new()
	sim_m6.stage_number = 50
	sim_m6.economy.scrap = 420000.0
	sim_m6.economy.lifetime_scrap = 5000000.0
	var econ_m6: Dictionary = sim_m6.economy.to_dict()
	econ_m6["bosses_defeated"] = [
		"iron_cathedral",
		"walking_foundry",
		"frozen_leviathan",
		"clockwork_colossus",
		"worldbreaker",
	]
	econ_m6["boss_records"] = {
		"iron_cathedral": {"best_sec": 38.5, "defeats": 3},
		"walking_foundry": {"best_sec": 52.0, "defeats": 2},
		"worldbreaker": {"best_sec": 94.25, "defeats": 1},
	}
	var payload_m6: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 50,
		"material_tier": 4,
		"high_score": 250000,
		"economy": econ_m6,
	}

	var exp_m6: String = SaveManagerScript.export_save_string(payload_m6)
	var imp_m6: Dictionary = SaveManagerScript.import_save_string(exp_m6, null)
	_assert(
		bool(imp_m6.get("ok", false)) and FileAccess.file_exists(TEST_SAVE_PATH),
		"(l1) Milestone 6 boss payload exports & imports atomically"
	)

	var verified_m6: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	var vp_m6: Dictionary = verified_m6.get("payload", {}) as Dictionary
	var ve_m6: Dictionary = vp_m6.get("economy", {}) as Dictionary
	var bd_m6: Array = ve_m6.get("bosses_defeated", []) as Array
	var br_m6: Dictionary = ve_m6.get("boss_records", {}) as Dictionary
	var ic_rec: Dictionary = br_m6.get("iron_cathedral", {}) as Dictionary
	var wb_rec: Dictionary = br_m6.get("worldbreaker", {}) as Dictionary
	_assert(
		bool(verified_m6.get("valid", false))
		and bd_m6.size() == 5
		and bd_m6.has("iron_cathedral")
		and bd_m6.has("worldbreaker")
		and is_equal_approx(float(ic_rec.get("best_sec", 0.0)), 38.5)
		and int(ic_rec.get("defeats", 0)) == 3
		and is_equal_approx(float(wb_rec.get("best_sec", 0.0)), 94.25)
		and int(wb_rec.get("defeats", 0)) == 1,
		"(l1) All 5 boss defeats & boss_records survive SHA-256 disk round-trip"
	)

	var sim_m6_load := MockSim.new()
	var load_m6: Dictionary = SaveManagerScript.load_game(sim_m6_load, null)
	_assert(
		bool(load_m6.get("loaded", false)) and is_equal_approx(sim_m6_load.economy.scrap, 420000.0),
		"(l1) load_game restores M6 save cleanly into EconomyState"
	)
	if "bosses_defeated" in sim_m6_load.economy and "boss_records" in sim_m6_load.economy:
		var live_bd: Array = sim_m6_load.economy.get("bosses_defeated") as Array
		var live_br: Dictionary = sim_m6_load.economy.get("boss_records") as Dictionary
		_assert(
			live_bd.size() == 5
			and live_bd.has("clockwork_colossus")
			and int((live_br.get("iron_cathedral", {}) as Dictionary).get("defeats", 0)) == 3,
			"(l1) Live EconomyState preserves M6 bosses_defeated & boss_records across load"
		)

	# --- (l2) Pre-M6 v2 backward compatibility (missing bosses_defeated & boss_records) ---
	_reset_isolated()
	var pre_m6_econ: Dictionary = sim_m6.economy.to_dict()
	pre_m6_econ.erase("bosses_defeated")
	pre_m6_econ.erase("boss_records")
	var pre_m6_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 9,
		"material_tier": 2,
		"high_score": 18000,
		"economy": pre_m6_econ,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_m6_payload, now_i), "", true))

	var pre_m6_v: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	var pre_m6_e: Dictionary = (pre_m6_v.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var sim_pre_m6 := MockSim.new()
	var res_pre_m6: Dictionary = SaveManagerScript.load_game(sim_pre_m6, null)
	_assert(
		bool(pre_m6_v.get("valid", false))
		and bool(res_pre_m6.get("loaded", false))
		and (pre_m6_e.get("bosses_defeated", ["bad"]) as Array).is_empty()
		and (pre_m6_e.get("boss_records", {"bad": 1}) as Dictionary).is_empty(),
		"(l2) Pre-M6 v2 save (omitting boss keys) loads cleanly with safe empty defaults"
	)

	# --- (l3) Toxic / wrong-type / unknown-boss / out-of-range boss sanitization ---
	_reset_isolated()
	var wt_boss_econ: Dictionary = pre_m6_econ.duplicate(true)
	wt_boss_econ["bosses_defeated"] = "CORRUPT_STRING"
	wt_boss_econ["boss_records"] = ["CORRUPT_ARRAY"]
	var wt_boss_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": wt_boss_econ})
	)
	var wt_be: Dictionary = (wt_boss_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	_assert(
		bool(wt_boss_val.get("valid", false))
		and (wt_be.get("bosses_defeated", ["bad"]) as Array).is_empty()
		and (wt_be.get("boss_records", {"bad": 1}) as Dictionary).is_empty(),
		"(l3a) Wrong-type bosses_defeated (String) & boss_records (Array) sanitize cleanly to empty"
	)

	var toxic_boss_econ: Dictionary = pre_m6_econ.duplicate(true)
	toxic_boss_econ["bosses_defeated"] = [
		" IRON_CATHEDRAL ",
		"iron_cathedral",
		"worldbreaker",
		"hacked_megaboss",
		"",
		null,
		42,
	]
	toxic_boss_econ["boss_records"] = {
		"hacked_megaboss": {"best_sec": 12.0, "defeats": 99},
		"iron_cathedral": {"best_sec": 9999999.0, "defeats": -5},
		"walking_foundry": {"best_sec": "NaN", "defeats": -3},
		"frozen_leviathan": "NOT_A_DICT",
		" WORLDBREAKER ": {"best_sec": 42.5, "defeats": 4},
	}
	var toxic_boss_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": toxic_boss_econ})
	)
	var tb_e: Dictionary = (toxic_boss_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var tb_bd: Array = tb_e.get("bosses_defeated", []) as Array
	var tb_br: Dictionary = tb_e.get("boss_records", {}) as Dictionary
	var tb_ic: Dictionary = tb_br.get("iron_cathedral", {}) as Dictionary
	var tb_wb: Dictionary = tb_br.get("worldbreaker", {}) as Dictionary
	_assert(
		bool(toxic_boss_val.get("valid", false))
		and tb_bd == ["iron_cathedral", "worldbreaker"]
		and not tb_br.has("hacked_megaboss")
		and not tb_br.has("walking_foundry")
		and not tb_br.has("frozen_leviathan")
		and is_equal_approx(float(tb_ic.get("best_sec", 0.0)), 86400.0)
		and int(tb_ic.get("defeats", -1)) == 0
		and is_equal_approx(float(tb_wb.get("best_sec", 0.0)), 42.5)
		and int(tb_wb.get("defeats", 0)) == 4,
		"(l3b) Toxic boss IDs/records allowlisted, deduplicated & clamped (best_sec<=86400, defeats>=0)"
	)


# ==============================================================================
# (m) Milestone 7 Prestige Skill Tree & Programmable Foreman Save Hardening
# ==============================================================================
func _test_m_milestone7_prestige_and_foreman_save_hardening() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())

	# --- (m1) Full M7 prestige_ranks & foreman_config save -> export/import -> disk round-trip ---
	var sim_m7 := MockSim.new()
	sim_m7.stage_number = 22
	sim_m7.economy.scrap = 950000.0
	sim_m7.economy.lifetime_scrap = 250000000.0
	sim_m7.economy.total_ascensions = 3
	var econ_m7: Dictionary = sim_m7.economy.to_dict()
	econ_m7["prestige_ranks"] = {
		"pt_demo_craters": 4,
		"pt_demo_crit": 2,
		"pt_auto_foreman": 1,
		"pt_auto_targeting": 3,
		"pt_auto_refinery": 2,
		"pt_elem_charges": 5,
		"pt_elem_infusion": 3,
	}
	econ_m7["foreman_config"] = {
		"enabled": true,
		"priority": "crew",
		"min_reserve_pct": 0.35,
		"buy_milestones_only": true,
		"preferred_crew": "cannons",
		"auto_stage_advance": false,
		"auto_refinery_enabled": true,
		"refinery_scrap_threshold": 1250000.0,
	}
	var payload_m7: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 22,
		"material_tier": 3,
		"high_score": 410000,
		"economy": econ_m7,
	}

	var exp_m7: String = SaveManagerScript.export_save_string(payload_m7)
	var imp_m7: Dictionary = SaveManagerScript.import_save_string(exp_m7, null)
	_assert(
		bool(imp_m7.get("ok", false)) and FileAccess.file_exists(TEST_SAVE_PATH),
		"(m1) Milestone 7 prestige & foreman payload exports & imports atomically"
	)

	var v_m7: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	var ve_m7: Dictionary = (v_m7.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var pr_m7: Dictionary = ve_m7.get("prestige_ranks", {}) as Dictionary
	var fc_m7: Dictionary = ve_m7.get("foreman_config", {}) as Dictionary
	_assert(
		bool(v_m7.get("valid", false))
		and int(pr_m7.get("pt_demo_craters", 0)) == 4
		and int(pr_m7.get("pt_demo_crit", 0)) == 2
		and int(pr_m7.get("pt_auto_foreman", 0)) == 1
		and int(pr_m7.get("pt_auto_refinery", 0)) == 2
		and int(pr_m7.get("pt_elem_infusion", 0)) == 3
		and bool(fc_m7.get("enabled", false)) == true
		and str(fc_m7.get("priority", "")) == "crew"
		and is_equal_approx(float(fc_m7.get("min_reserve_pct", -1.0)), 0.35)
		and bool(fc_m7.get("buy_milestones_only", false)) == true
		and str(fc_m7.get("preferred_crew", "")) == "cannons"
		and bool(fc_m7.get("auto_stage_advance", true)) == false
		and bool(fc_m7.get("auto_refinery_enabled", false)) == true
		and is_equal_approx(float(fc_m7.get("refinery_scrap_threshold", 0.0)), 1250000.0),
		"(m1) All 3 prestige branches & full AutoForeman config survive SHA-256 disk round-trip"
	)

	var sim_m7_load := MockSim.new()
	var load_m7: Dictionary = SaveManagerScript.load_game(sim_m7_load, null)
	_assert(
		bool(load_m7.get("loaded", false)) and is_equal_approx(sim_m7_load.economy.scrap, 950000.0),
		"(m1) load_game restores M7 save cleanly into EconomyState"
	)
	if "prestige_ranks" in sim_m7_load.economy and "foreman_config" in sim_m7_load.economy:
		var live_pr: Dictionary = sim_m7_load.economy.get("prestige_ranks") as Dictionary
		var live_fc: Dictionary = sim_m7_load.economy.get("foreman_config") as Dictionary
		_assert(
			int(live_pr.get("pt_demo_crit", 0)) == 2
			and int(live_pr.get("pt_auto_foreman", 0)) == 1
			and str(live_fc.get("priority", "")) == "crew"
			and str(live_fc.get("preferred_crew", "")) == "cannons",
			"(m1) Live EconomyState preserves M7 prestige_ranks & foreman_config across load"
		)

	# --- (m2) Pre-M7 v2 backward compatibility (missing prestige_ranks & foreman_config) ---
	_reset_isolated()
	var pre_m7_econ: Dictionary = sim_m7.economy.to_dict()
	pre_m7_econ.erase("prestige_ranks")
	pre_m7_econ.erase("foreman_config")
	var pre_m7_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 10,
		"material_tier": 2,
		"high_score": 25000,
		"economy": pre_m7_econ,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_m7_payload, now_i), "", true))

	var pre_m7_v: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	var pre_m7_e: Dictionary = (pre_m7_v.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var pre_fc: Dictionary = pre_m7_e.get("foreman_config", {}) as Dictionary
	var sim_pre_m7 := MockSim.new()
	var res_pre_m7: Dictionary = SaveManagerScript.load_game(sim_pre_m7, null)
	_assert(
		bool(pre_m7_v.get("valid", false))
		and bool(res_pre_m7.get("loaded", false))
		and (pre_m7_e.get("prestige_ranks", {"bad": 1}) as Dictionary).is_empty()
		and bool(pre_fc.get("enabled", true)) == false
		and str(pre_fc.get("priority", "")) == "balanced"
		and is_equal_approx(float(pre_fc.get("min_reserve_pct", -1.0)), 0.20)
		and str(pre_fc.get("preferred_crew", "")) == "all"
		and bool(pre_fc.get("auto_stage_advance", false)) == true
		and is_equal_approx(float(pre_fc.get("refinery_scrap_threshold", 0.0)), 500000.0),
		"(m2) Pre-M7 v2 save (omitting prestige/foreman keys) loads cleanly with safe defaults"
	)

	# --- (m3) Toxic / wrong-type / over-cap / unknown-node sanitization ---
	_reset_isolated()
	var wt_m7_econ: Dictionary = pre_m7_econ.duplicate(true)
	wt_m7_econ["prestige_ranks"] = "CORRUPT_STRING"
	wt_m7_econ["foreman_config"] = ["CORRUPT_ARRAY"]
	var wt_m7_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": wt_m7_econ})
	)
	var wt_m7_e: Dictionary = (wt_m7_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	_assert(
		bool(wt_m7_val.get("valid", false))
		and (wt_m7_e.get("prestige_ranks", {"bad": 1}) as Dictionary).is_empty()
		and str((wt_m7_e.get("foreman_config", {}) as Dictionary).get("priority", "")) == "balanced",
		"(m3a) Wrong-type prestige_ranks (String) & foreman_config (Array) sanitize cleanly to safe defaults"
	)

	var toxic_m7_econ: Dictionary = pre_m7_econ.duplicate(true)
	toxic_m7_econ["prestige_ranks"] = {
		"pt_hacked_godmode": 99,
		"pt_demo_craters": -5,
		"pt_demo_collapse": "NaN",
		"pt_auto_foreman": 99,    # max_rank = 1
		"pt_demo_crit": 12,       # max_rank = 3
		"pt_elem_charges": 99,    # max_rank = 5
		" PT_AUTO_TARGETING ": 3, # valid (case/space normalized)
	}
	toxic_m7_econ["foreman_config"] = {
		"enabled": true,
		"priority": "hacked_mode",
		"min_reserve_pct": 1.75,
		"buy_milestones_only": false,
		"preferred_crew": "god_squad",
		"auto_stage_advance": true,
		"auto_refinery_enabled": true,
		"refinery_scrap_threshold": 50.0,
	}
	var tox_m7_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": toxic_m7_econ})
	)
	var tm7_e: Dictionary = (tox_m7_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var tm7_pr: Dictionary = tm7_e.get("prestige_ranks", {}) as Dictionary
	var tm7_fc: Dictionary = tm7_e.get("foreman_config", {}) as Dictionary
	_assert(
		bool(tox_m7_val.get("valid", false))
		and not tm7_pr.has("pt_hacked_godmode")
		and not tm7_pr.has("pt_demo_craters")
		and not tm7_pr.has("pt_demo_collapse")
		and int(tm7_pr.get("pt_auto_foreman", 0)) == 1
		and int(tm7_pr.get("pt_demo_crit", 0)) == 3
		and int(tm7_pr.get("pt_elem_charges", 0)) == 5
		and int(tm7_pr.get("pt_auto_targeting", 0)) == 3
		and str(tm7_fc.get("priority", "")) == "balanced"
		and str(tm7_fc.get("preferred_crew", "")) == "all"
		and is_equal_approx(float(tm7_fc.get("min_reserve_pct", -1.0)), 0.80)
		and is_equal_approx(float(tm7_fc.get("refinery_scrap_threshold", 0.0)), 1000.0),
		"(m3b) Toxic prestige_ranks allowlisted & clamped to max_rank; foreman_config allowlisted & clamped"
	)

	var nan_fc_econ: Dictionary = pre_m7_econ.duplicate(true)
	nan_fc_econ["foreman_config"] = {
		"priority": "expansion",
		"preferred_crew": "specialists",
		"min_reserve_pct": "NaN",
		"refinery_scrap_threshold": "Inf",
	}
	var nan_fc_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": nan_fc_econ})
	)
	var nan_fc: Dictionary = ((nan_fc_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary).get("foreman_config", {}) as Dictionary
	_assert(
		bool(nan_fc_val.get("valid", false))
		and str(nan_fc.get("priority", "")) == "expansion"
		and str(nan_fc.get("preferred_crew", "")) == "specialists"
		and is_equal_approx(float(nan_fc.get("min_reserve_pct", -1.0)), 0.20)
		and is_equal_approx(float(nan_fc.get("refinery_scrap_threshold", 0.0)), 500000.0),
		"(m3c) NaN/Inf foreman_config numeric fields fall back cleanly to safe defaults (0.20, 500000)"
	)


# ==============================================================================
# (n) Milestone 8 Boss Equipment & Collection Museum Save Hardening
# ==============================================================================
func _test_n_milestone8_equipment_and_collection_save_hardening() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())

	# --- (n1) Full M8 equipment & collection save -> export/import -> SHA-256 disk round-trip ---
	var sim_m8 := MockSim.new()
	sim_m8.stage_number = 50
	sim_m8.economy.scrap = 1500000.0
	sim_m8.economy.lifetime_scrap = 400000000.0
	var econ_m8: Dictionary = sim_m8.economy.to_dict()
	econ_m8["equipment_owned"] = [
		"eq_bat_demo_order",
		"eq_bat_rebar_club",
		"eq_gloves_thunderclap",
		"eq_helmet_foremans_crown",
		"eq_boots_aftershock",
		"eq_pack_pocket_reactor",
	]
	econ_m8["equipped_gear"] = {
		"bat": "eq_bat_demo_order",
		"gloves": "eq_gloves_thunderclap",
		"helmet": "eq_helmet_foremans_crown",
		"boots": "eq_boots_aftershock",
		"backpack": "eq_pack_pocket_reactor",
	}
	econ_m8["collection"] = {
		"reactions_discovered": ["THERMAL_SHOCK", "OVERLOAD", "TOXIC_IGNITION"],
		"materials_discovered": [1, 3, 5, 8],
		"lifetime_voxels_destroyed": 1250000,
		"largest_collapse_voxels": 4032,
		"highest_combo": 147,
	}
	var payload_m8: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 50,
		"material_tier": 4,
		"high_score": 880000,
		"economy": econ_m8,
	}

	var exp_m8: String = SaveManagerScript.export_save_string(payload_m8)
	var imp_m8: Dictionary = SaveManagerScript.import_save_string(exp_m8, null)
	_assert(
		bool(imp_m8.get("ok", false)) and FileAccess.file_exists(TEST_SAVE_PATH),
		"(n1) Milestone 8 equipment & collection payload exports & imports atomically"
	)

	var v_m8: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	var ve_m8: Dictionary = (v_m8.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var eq_own: Array = ve_m8.get("equipment_owned", []) as Array
	var eq_gear: Dictionary = ve_m8.get("equipped_gear", {}) as Dictionary
	var col_m8: Dictionary = ve_m8.get("collection", {}) as Dictionary
	var col_r: Array = col_m8.get("reactions_discovered", []) as Array
	var col_m: Array = col_m8.get("materials_discovered", []) as Array
	_assert(
		bool(v_m8.get("valid", false))
		and eq_own.size() == 6
		and eq_own.has("eq_bat_demo_order")
		and eq_own.has("eq_pack_pocket_reactor")
		and str(eq_gear.get("bat", "")) == "eq_bat_demo_order"
		and str(eq_gear.get("gloves", "")) == "eq_gloves_thunderclap"
		and str(eq_gear.get("helmet", "")) == "eq_helmet_foremans_crown"
		and str(eq_gear.get("boots", "")) == "eq_boots_aftershock"
		and str(eq_gear.get("backpack", "")) == "eq_pack_pocket_reactor"
		and col_r.size() == 3
		and col_r.has("THERMAL_SHOCK")
		and col_m.size() == 4
		and int(col_m8.get("lifetime_voxels_destroyed", 0)) == 1250000
		and int(col_m8.get("largest_collapse_voxels", 0)) == 4032
		and int(col_m8.get("highest_combo", 0)) == 147,
		"(n1) All 5 gear slots, Boss Legendaries & Collection records survive SHA-256 disk round-trip"
	)

	var sim_m8_load := MockSim.new()
	var load_m8: Dictionary = SaveManagerScript.load_game(sim_m8_load, null)
	_assert(
		bool(load_m8.get("loaded", false)) and is_equal_approx(sim_m8_load.economy.scrap, 1500000.0),
		"(n1) load_game restores M8 save cleanly into EconomyState"
	)
	if "equipment_owned" in sim_m8_load.economy and "equipped_gear" in sim_m8_load.economy:
		var live_own: Array = sim_m8_load.economy.get("equipment_owned") as Array
		var live_gear: Dictionary = sim_m8_load.economy.get("equipped_gear") as Dictionary
		_assert(
			live_own.size() == 6
			and str(live_gear.get("bat", "")) == "eq_bat_demo_order"
			and str(live_gear.get("backpack", "")) == "eq_pack_pocket_reactor",
			"(n1) Live EconomyState preserves M8 equipment_owned & equipped_gear across load"
		)

	# --- (n2) Pre-M8 v2 backward compatibility (missing equipment & collection keys) ---
	_reset_isolated()
	var pre_m8_econ: Dictionary = sim_m8.economy.to_dict()
	pre_m8_econ.erase("equipment_owned")
	pre_m8_econ.erase("equipped_gear")
	pre_m8_econ.erase("collection")
	var pre_m8_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 12,
		"material_tier": 2,
		"high_score": 30000,
		"economy": pre_m8_econ,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_m8_payload, now_i), "", true))

	var pre_m8_v: Dictionary = SaveManagerScript.parse_and_verify(_read_text(TEST_SAVE_PATH), false)
	var pre_m8_e: Dictionary = (pre_m8_v.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var pre_col: Dictionary = pre_m8_e.get("collection", {}) as Dictionary
	var sim_pre_m8 := MockSim.new()
	var res_pre_m8: Dictionary = SaveManagerScript.load_game(sim_pre_m8, null)
	_assert(
		bool(pre_m8_v.get("valid", false))
		and bool(res_pre_m8.get("loaded", false))
		and (pre_m8_e.get("equipment_owned", ["bad"]) as Array).is_empty()
		and (pre_m8_e.get("equipped_gear", {"bad": 1}) as Dictionary).is_empty()
		and (pre_col.get("reactions_discovered", ["bad"]) as Array).is_empty()
		and (pre_col.get("materials_discovered", ["bad"]) as Array).is_empty()
		and int(pre_col.get("lifetime_voxels_destroyed", -1)) == 0
		and int(pre_col.get("largest_collapse_voxels", -1)) == 0
		and int(pre_col.get("highest_combo", -1)) == 0,
		"(n2) Pre-M8 v2 save (omitting equipment/collection keys) loads cleanly with safe empty/zero defaults"
	)

	# --- (n3) Toxic / wrong-type / unowned / cross-slot / NaN sanitization ---
	_reset_isolated()
	var wt_m8_econ: Dictionary = pre_m8_econ.duplicate(true)
	wt_m8_econ["equipment_owned"] = "CORRUPT_STRING"
	wt_m8_econ["equipped_gear"] = ["CORRUPT_ARRAY"]
	wt_m8_econ["collection"] = "CORRUPT_COLLECTION"
	var wt_m8_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": wt_m8_econ})
	)
	var wt_m8_e: Dictionary = (wt_m8_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	_assert(
		bool(wt_m8_val.get("valid", false))
		and (wt_m8_e.get("equipment_owned", ["bad"]) as Array).is_empty()
		and (wt_m8_e.get("equipped_gear", {"bad": 1}) as Dictionary).is_empty()
		and int((wt_m8_e.get("collection", {}) as Dictionary).get("highest_combo", -1)) == 0,
		"(n3a) Wrong-type equipment_owned, equipped_gear & collection sanitize cleanly to safe defaults"
	)

	var toxic_m8_econ: Dictionary = pre_m8_econ.duplicate(true)
	toxic_m8_econ["equipment_owned"] = [
		" EQ_BAT_DEMO_ORDER ",
		"eq_bat_demo_order",
		"eq_gloves_chalk_grip",
		"eq_hacked_godsword",
		"",
		null,
		999,
	]
	toxic_m8_econ["equipped_gear"] = {
		"bat": "eq_bat_demo_order",          # valid, owned, matching bat slot
		"gloves": " EQ_GLOVES_CHALK_GRIP ",  # valid, owned, matching gloves slot (case/space normalized)
		"backpack": "eq_pack_pocket_reactor",# valid ID & slot, but NOT owned -> MUST be rejected!
		"helmet": "eq_bat_demo_order",       # cross-slot mismatch (bat in helmet slot) -> MUST be rejected!
		"boots": "eq_hacked_boots",          # unknown ID -> MUST be rejected!
		"ring": "eq_bat_demo_order",         # invalid slot -> MUST be rejected!
	}
	toxic_m8_econ["collection"] = {
		"reactions_discovered": ["THERMAL_SHOCK", "THERMAL_SHOCK", "", null, "r".repeat(120)],
		"materials_discovered": [-1, 3, 3, 7, 999, "NaN", "Inf", null],
		"lifetime_voxels_destroyed": -500,
		"largest_collapse_voxels": "NaN",
		"highest_combo": "-Inf",
	}
	var tox_m8_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": toxic_m8_econ})
	)
	var tm8_e: Dictionary = (tox_m8_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var tm8_own: Array = tm8_e.get("equipment_owned", []) as Array
	var tm8_gear: Dictionary = tm8_e.get("equipped_gear", {}) as Dictionary
	var tm8_col: Dictionary = tm8_e.get("collection", {}) as Dictionary
	var tm8_r: Array = tm8_col.get("reactions_discovered", []) as Array
	var tm8_m: Array = tm8_col.get("materials_discovered", []) as Array
	_assert(
		bool(tox_m8_val.get("valid", false))
		and tm8_own == ["eq_bat_demo_order", "eq_gloves_chalk_grip"]
		and tm8_gear.size() == 2
		and str(tm8_gear.get("bat", "")) == "eq_bat_demo_order"
		and str(tm8_gear.get("gloves", "")) == "eq_gloves_chalk_grip"
		and not tm8_gear.has("backpack")
		and not tm8_gear.has("helmet")
		and not tm8_gear.has("boots")
		and not tm8_gear.has("ring")
		and tm8_r.size() == 2
		and str(tm8_r[1]).length() == 64
		and tm8_m == [3, 7]
		and int(tm8_col.get("lifetime_voxels_destroyed", -1)) == 0
		and int(tm8_col.get("largest_collapse_voxels", -1)) == 0
		and int(tm8_col.get("highest_combo", -1)) == 0,
		"(n3b) Toxic gear/collection allowlisted & deduplicated; unowned/cross-slot gear & NaN/negative counts sanitized"
	)


# ==============================================================================
# (o) Milestone 10: Playable Characters Persistence, Pre-M10 Compat & Sanitization
# ==============================================================================
func _test_o_milestone10_characters_save_hardening() -> void:
	var now_i: int = int(Time.get_unix_time_from_system())

	# --- (o1) Round-trip save/load & Ascension persistence for characters_unlocked + active_character_id ---
	_reset_isolated()
	var sim_m10 := MockSim.new()
	sim_m10.stage_number = 12
	sim_m10.economy.highest_stage_cleared = 12
	sim_m10.economy.scrap = 500000.0
	sim_m10.economy.run_scrap = 500000.0
	sim_m10.economy.lifetime_scrap = 5000000.0
	sim_m10.economy.ledger.grant_raw("relics", 250.0, "test")
	var u_bull: bool = sim_m10.economy.try_unlock_character("bulldozer")
	var u_ace: bool = sim_m10.economy.try_unlock_character("ace")
	var sel_bull: bool = sim_m10.economy.select_character("bulldozer")
	SaveManagerScript.save_game(sim_m10, null)

	var sim_m10_re := MockSim.new()
	var load_res: Dictionary = SaveManagerScript.load_game(sim_m10_re, null)
	# Also verify Ascension retains unlocked characters and active selection
	sim_m10_re.economy.lifetime_scrap = 1e9
	sim_m10_re.economy.run_scrap = 1e9
	var asc_res: Dictionary = sim_m10_re.economy.perform_ascension()
	_assert(
		bool(load_res.get("loaded", false))
		and u_bull and u_ace and sel_bull
		and sim_m10_re.economy.is_character_unlocked("slugger")
		and sim_m10_re.economy.is_character_unlocked("bulldozer")
		and sim_m10_re.economy.is_character_unlocked("ace")
		and not sim_m10_re.economy.is_character_unlocked("alchemist")
		and sim_m10_re.economy.active_character_id == "bulldozer"
		and bool(asc_res.get("ok", false))
		and sim_m10_re.economy.is_character_unlocked("ace")
		and sim_m10_re.economy.active_character_id == "bulldozer",
		"(o1) M10 characters_unlocked & active_character_id persist across save/load and survive Ascension"
	)

	# --- (o2) Pre-M10 v2 save (omitting character keys) loads cleanly with starter slugger ---
	_reset_isolated()
	var pre_m10_econ: Dictionary = sim_m10.economy.to_dict()
	pre_m10_econ.erase("characters_unlocked")
	pre_m10_econ.erase("active_character_id")
	var pre_m10_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 6,
		"material_tier": 2,
		"high_score": 45000,
		"economy": pre_m10_econ,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_m10_payload, now_i), "", true))
	var sim_pre_m10 := MockSim.new()
	var pre_res: Dictionary = SaveManagerScript.load_game(sim_pre_m10, null)
	_assert(
		bool(pre_res.get("loaded", false))
		and sim_pre_m10.economy.characters_unlocked == ["slugger"]
		and sim_pre_m10.economy.active_character_id == "slugger",
		"(o2) Pre-M10 v2 save (omitting character keys) defaults cleanly to ['slugger'] & 'slugger'"
	)

	# --- (o3a) Wrong-type character fields sanitize safely ---
	var wt_econ: Dictionary = pre_m10_econ.duplicate(true)
	wt_econ["characters_unlocked"] = "NOT_AN_ARRAY"
	wt_econ["active_character_id"] = 99999
	var wt_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": wt_econ})
	)
	var wt_e: Dictionary = (wt_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	_assert(
		bool(wt_val.get("valid", false))
		and (wt_e.get("characters_unlocked", []) as Array) == ["slugger"]
		and str(wt_e.get("active_character_id", "")) == "slugger",
		"(o3a) Wrong-type characters_unlocked / active_character_id sanitize safely to starter defaults"
	)

	# --- (o3b) Toxic / unknown / duplicate / locked active_character_id sanitization ---
	var tox_econ: Dictionary = pre_m10_econ.duplicate(true)
	tox_econ["characters_unlocked"] = [" ACE ", "ace", "hacked_god", "", null, 42]
	tox_econ["active_character_id"] = "alchemist" # NOT in unlocked list -> must fall back to "slugger"!
	var tox_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": tox_econ})
	)
	var tox_e: Dictionary = (tox_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var tox_list: Array = tox_e.get("characters_unlocked", []) as Array
	_assert(
		bool(tox_val.get("valid", false))
		and tox_list.has("slugger")
		and tox_list.has("ace")
		and tox_list.size() == 2
		and str(tox_e.get("active_character_id", "")) == "slugger",
		"(o3b) Toxic characters_unlocked allowlisted/deduped with mandatory 'slugger'; locked active_character_id falls back to 'slugger'"
	)


# ==============================================================================
# (p) Milestone 12: Void Evolutions, Void Mantle & Mastery Trials Save Hardening
# ==============================================================================
func _test_p_milestone12_void_and_trials_save_hardening() -> void:
	var now_i: int = int(Time.get_unix_time_from_system())

	# --- (p1) Round-trip save/load & Ascension retention for trials_completed, void_* evos & void_mantle ---
	_reset_isolated()
	var sim_m12 := MockSim.new()
	sim_m12.stage_number = 15
	sim_m12.economy.highest_stage_cleared = 15
	sim_m12.economy.total_ascensions = 2
	sim_m12.economy.scrap = 1e14
	sim_m12.economy.run_scrap = 1e14
	sim_m12.economy.lifetime_scrap = 1e14
	sim_m12.economy.add_core_shards(500)
	sim_m12.economy.record_stage_clear(2, 0)
	sim_m12.economy.ledger.grant_raw("essence", 1e6, "test")
	sim_m12.economy.levels["elem_void_unlock"] = 1
	sim_m12.economy.recompute_stats()
	var u1: bool = sim_m12.economy.try_unlock_evolution("void_singularity")
	var u2: bool = sim_m12.economy.try_unlock_evolution("void_event_horizon")
	var u3: bool = sim_m12.economy.try_unlock_evolution("void_devourer")
	var g_vm: bool = sim_m12.economy.grant_equipment("void_mantle") and sim_m12.economy.equip_item("void_mantle")
	var t1: bool = sim_m12.economy.record_trial_completion("trial_lone_slugger")
	var t2: bool = sim_m12.economy.record_trial_completion("trial_zero_g")
	SaveManagerScript.save_game(sim_m12, null)

	var sim_m12_re := MockSim.new()
	var load_res: Dictionary = SaveManagerScript.load_game(sim_m12_re, null)
	sim_m12_re.economy.lifetime_scrap = 1e15
	sim_m12_re.economy.run_scrap = 1e15
	var asc_res: Dictionary = sim_m12_re.economy.perform_ascension()
	_assert(
		bool(load_res.get("loaded", false))
		and u1 and u2 and u3 and g_vm and t1 and t2
		and sim_m12_re.economy.get_active_evolution_id(5) == "void_devourer"
		and sim_m12_re.economy.get_equipped_item("backpack") == "void_mantle"
		and sim_m12_re.economy.is_trial_completed("trial_lone_slugger")
		and sim_m12_re.economy.is_trial_completed("trial_zero_g")
		and sim_m12_re.economy.trials_completed.size() == 2
		and bool(asc_res.get("ok", false))
		and sim_m12_re.economy.is_trial_completed("trial_lone_slugger")
		and sim_m12_re.economy.get_equipped_item("backpack") == "void_mantle",
		"(p1) M12 Void evolutions, void_mantle & trials_completed persist across save/load and survive Ascension"
	)

	# --- (p2) Pre-M12 v2 save (omitting trials_completed) loads cleanly ---
	_reset_isolated()
	var pre_m12_econ: Dictionary = sim_m12.economy.to_dict()
	pre_m12_econ.erase("trials_completed")
	var pre_m12_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 8,
		"material_tier": 2,
		"high_score": 60000,
		"economy": pre_m12_econ,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_m12_payload, now_i), "", true))
	var sim_pre_m12 := MockSim.new()
	var pre_res: Dictionary = SaveManagerScript.load_game(sim_pre_m12, null)
	_assert(
		bool(pre_res.get("loaded", false)) and sim_pre_m12.economy.trials_completed.is_empty(),
		"(p2) Pre-M12 v2 save (omitting trials_completed) loads cleanly with empty trials_completed"
	)

	# --- (p3a) Wrong-type trials_completed sanitizes safely ---
	var wt_econ: Dictionary = pre_m12_econ.duplicate(true)
	wt_econ["trials_completed"] = "CORRUPT_TRIALS_STRING"
	var wt_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": wt_econ})
	)
	var wt_e: Dictionary = (wt_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	_assert(
		bool(wt_val.get("valid", false)) and (wt_e.get("trials_completed", ["bad"]) as Array).is_empty(),
		"(p3a) Wrong-type trials_completed sanitizes cleanly to []"
	)

	# --- (p3b) Toxic / unknown / duplicate trials_completed allowlisted & deduplicated ---
	var tox_econ: Dictionary = pre_m12_econ.duplicate(true)
	tox_econ["trials_completed"] = [" TRIAL_BLITZ_90 ", "trial_blitz_90", "trial_zero_g", "trial_hacked_god", "", null, 999]
	var tox_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": tox_econ})
	)
	var tox_e: Dictionary = (tox_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var tox_t: Array = tox_e.get("trials_completed", []) as Array
	_assert(
		bool(tox_val.get("valid", false))
		and tox_t.size() == 2
		and tox_t.has("trial_blitz_90")
		and tox_t.has("trial_zero_g"),
		"(p3b) Toxic trials_completed allowlisted & deduplicated cleanly (%s)" % str(tox_t)
	)


# ==============================================================================
# (q) Milestone 19 Projectile Synergy Discovery Persistence & Sanitization
# ==============================================================================
func _test_q_milestone19_synergies_save_hardening() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())

	# (q1) Save & Reload Round-Trip for synergies_discovered & synergy_counts
	var sim_q := MockSim.new()
	sim_q.economy.collection.record_synergy("THERMAL_FRACTURE")
	sim_q.economy.collection.record_synergy("THERMAL_FRACTURE")
	sim_q.economy.collection.record_synergy("HYDRO_ARC")
	sim_q.economy.collection.record_synergy("SINGULARITY_DETONATION")
	SaveManagerScript.save_game(sim_q, null)

	var sim_q2 := MockSim.new()
	var load_q: Dictionary = SaveManagerScript.load_game(sim_q2, null)
	_assert(
		bool(load_q.get("loaded", false))
		and sim_q2.economy.collection.synergies_discovered.size() == 3
		and sim_q2.economy.collection.get_synergy_count("THERMAL_FRACTURE") == 2
		and sim_q2.economy.collection.get_synergy_count("HYDRO_ARC") == 1
		and is_equal_approx(sim_q2.economy.collection.get_synergy_scrap_mult(), 1.06),
		"(q1) M19 Synergies round-trip through SaveManager (3 discovered, TF=2x, +6% mult)"
	)

	# (q2) Toxic / tampered synergy IDs, duplicates & negative/absurd counts sanitized cleanly
	var tox_econ: Dictionary = sim_q.economy.to_dict()
	var tox_col: Dictionary = tox_econ.get("collection", {}) as Dictionary
	tox_col["synergies_discovered"] = ["THERMAL_FRACTURE", "THERMAL_FRACTURE", "FAKE_NUKE", 12345, "CRYO_SHATTER"]
	tox_col["synergy_counts"] = {
		"THERMAL_FRACTURE": 999999999,
		"CRYO_SHATTER": -42,
		"FAKE_NUKE": 500,
	}
	tox_econ["collection"] = tox_col
	var tox_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": tox_econ})
	)
	var san_e: Dictionary = (tox_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var san_c: Dictionary = san_e.get("collection", {}) as Dictionary
	var san_disc: Array = san_c.get("synergies_discovered", []) as Array
	var san_cnts: Dictionary = san_c.get("synergy_counts", {}) as Dictionary
	_assert(
		bool(tox_val.get("valid", false))
		and san_disc.size() == 2
		and san_disc.has("THERMAL_FRACTURE")
		and san_disc.has("CRYO_SHATTER")
		and not san_disc.has("FAKE_NUKE")
		and int(san_cnts.get("THERMAL_FRACTURE", 0)) == 9999999
		and not san_cnts.has("CRYO_SHATTER")
		and not san_cnts.has("FAKE_NUKE"),
		"(q2) M19 Toxic synergies_discovered & synergy_counts allowlisted, deduped & clamped (0..9999999)"
	)

	# (q3) Pre-M19 save lacking synergies_discovered / synergy_counts loads with 0 errors & empty defaults
	var pre_econ: Dictionary = sim_q.economy.to_dict()
	var pre_col: Dictionary = pre_econ.get("collection", {}) as Dictionary
	pre_col.erase("synergies_discovered")
	pre_col.erase("synergy_counts")
	pre_econ["collection"] = pre_col
	var pre_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 2,
		"material_tier": 1,
		"high_score": 500,
		"economy": pre_econ,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_payload, now_i), "", true))
	var sim_pre := MockSim.new()
	var res_pre: Dictionary = SaveManagerScript.load_game(sim_pre, null)
	_assert(
		bool(res_pre.get("loaded", false))
		and sim_pre.economy.collection.synergies_discovered.is_empty()
		and sim_pre.economy.collection.synergy_counts.is_empty()
		and is_equal_approx(sim_pre.economy.collection.get_synergy_scrap_mult(), 1.0),
		"(q3) Pre-M19 save missing synergy fields loads cleanly with empty defaults & 1.0x mult"
	)


# ==============================================================================
# (r) Milestone 20 Pinned Upgrades, Build Presets & Foreman Queue Persistence
# ==============================================================================
func _test_r_milestone20_qol_save_hardening() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())

	# (r1) Round-trip of pinned_upgrades, build_presets & foreman_config.purchase_queue
	var sim_r := MockSim.new()
	sim_r.economy.grant_equipment("eq_bat_demo_order")
	sim_r.economy.equip_item("eq_bat_demo_order")
	sim_r.economy.toggle_pin_upgrade("upg_ball_dmg")
	sim_r.economy.toggle_pin_upgrade("crew_rookie_batter")
	sim_r.economy.foreman_config["purchase_queue"] = ["crew_pitching_cannon", "upg_ball_dmg"]
	sim_r.economy.save_build_preset(0, "Boss Crusher")
	SaveManagerScript.save_game(sim_r, null)

	var sim_r2 := MockSim.new()
	var load_r: Dictionary = SaveManagerScript.load_game(sim_r2, null)
	var q_loaded: Array = sim_r2.economy.foreman_config.get("purchase_queue", []) as Array
	var presets_r2: Array[Dictionary] = sim_r2.economy.get_build_presets()
	_assert(
		bool(load_r.get("loaded", false))
		and sim_r2.economy.get_pinned_upgrades().size() == 2
		and sim_r2.economy.is_upgrade_pinned("upg_ball_dmg")
		and q_loaded.size() == 2 and str(q_loaded[0]) == "crew_pitching_cannon"
		and presets_r2.size() == 3 and str(presets_r2[0].get("label", "")) == "Boss Crusher",
		"(r1) M20 pinned_upgrades, build_presets & foreman purchase_queue round-trip cleanly"
	)

	# (r2) Toxic inputs (>2 pins, >8 queue, invalid IDs, unowned gear in presets, bad slots) sanitized cleanly
	var tox_e: Dictionary = sim_r.economy.to_dict()
	tox_e["pinned_upgrades"] = ["upg_ball_dmg", "FAKE_UPG", "crew_rookie_batter", "crew_pitching_cannon", "upg_ball_dmg"]
	var tox_fc: Dictionary = tox_e.get("foreman_config", {}) as Dictionary
	var huge_q: Array = ["FAKE_ID", "ref_scrap_to_shards"]
	for _i: int in range(12):
		huge_q.append("upg_ball_dmg")
	tox_fc["purchase_queue"] = huge_q
	tox_e["foreman_config"] = tox_fc
	tox_e["build_presets"] = [
		{"label": "A", "character_id": "not_a_char", "equipped_gear": {"bat": "eq_bat_rebar_club", "fake_slot": "x"}, "active_evolutions": {}, "foreman": {}},
		{"label": "B"},
		{"label": "C"},
		{"label": "OVERFLOW_SLOT_4"},
	]
	var tox_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": tox_e})
	)
	var san_e: Dictionary = (tox_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var san_pins: Array = san_e.get("pinned_upgrades", []) as Array
	var san_q: Array = (san_e.get("foreman_config", {}) as Dictionary).get("purchase_queue", []) as Array
	var san_presets: Array = san_e.get("build_presets", []) as Array
	_assert(
		bool(tox_val.get("valid", false))
		and san_pins.size() <= 2 and not san_pins.has("FAKE_UPG")
		and san_q.size() <= 8 and not san_q.has("FAKE_ID") and not san_q.has("ref_scrap_to_shards")
		and san_presets.size() == 3,
		"(r2) M20 Toxic pins(<=2), queue(<=8, no invalid/refinery) & presets(==3) sanitized cleanly"
	)

	# (r3) Pre-M20 save lacking pinned_upgrades, build_presets & purchase_queue loads cleanly
	var pre_e: Dictionary = sim_r.economy.to_dict()
	pre_e.erase("pinned_upgrades")
	pre_e.erase("build_presets")
	var pre_fc: Dictionary = pre_e.get("foreman_config", {}) as Dictionary
	pre_fc.erase("purchase_queue")
	pre_e["foreman_config"] = pre_fc
	var pre_payload: Dictionary = {
		"schema": 2,
		"saved_unix": float(now_i),
		"stage_number": 2,
		"material_tier": 1,
		"high_score": 500,
		"economy": pre_e,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_payload, now_i), "", true))
	var sim_pre := MockSim.new()
	var res_pre: Dictionary = SaveManagerScript.load_game(sim_pre, null)
	_assert(
		bool(res_pre.get("loaded", false))
		and sim_pre.economy.get_pinned_upgrades().is_empty()
		and (sim_pre.economy.foreman_config.get("purchase_queue", []) as Array).is_empty(),
		"(r3) Pre-M20 save missing pinned_upgrades, build_presets & purchase_queue loads with clean empty defaults"
	)


# ==============================================================================
# (s) Milestone 22 Crew Roster, Ascension History & 18-Gear Save Persistence
# ==============================================================================
func _test_s_milestone22_heart_and_soul_save_hardening() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())

	# (s1) Round-trip of crew_roster (Hank favorited), ascension_history & M22 legendary gear
	var sim_s := MockSim.new()
	var hank: Dictionary = sim_s.economy.meta.crew_roster.ensure_recruited(0, 1)
	var s_evs: Array[Dictionary] = []
	sim_s.economy.meta.crew_roster.record_contribution(0, 3500, 90, s_evs)
	sim_s.economy.meta.crew_roster.toggle_favorite(str(hank["id"]))
	sim_s.economy.meta.record_ascension_run({"run_sec": 2100.0, "buildings_destroyed": 11, "largest_collapse": 720, "peak_sps": 32000.0})
	sim_s.economy.grant_equipment("eq_bat_bell_ringer")
	sim_s.economy.equip_item("eq_bat_bell_ringer")
	SaveManagerScript.save_game(sim_s, null)

	var sim_s2 := MockSim.new()
	var load_s: Dictionary = SaveManagerScript.load_game(sim_s2, null)
	var favs_s2: Array[Dictionary] = sim_s2.economy.meta.crew_roster.get_favorites()
	_assert(
		bool(load_s.get("loaded", false))
		and favs_s2.size() == 1 and str(favs_s2[0].get("name", "")) == "Hank"
		and sim_s2.economy.meta.ascension_history.size() == 1
		and sim_s2.economy.get_equipped_item("bat") == "eq_bat_bell_ringer",
		"(s1) M22 crew_roster (Hank fav), ascension_history & eq_bat_bell_ringer round-trip cleanly"
	)

	# (s2) Toxic inputs (>12 crew, >3 favorites, invalid trait/equipment, negative stats, >5 history) sanitized cleanly
	var tox_e: Dictionary = sim_s.economy.to_dict()
	var bad_emps: Array = []
	for i: int in range(18):
		bad_emps.append({
			"id": "emp_%d" % i, "name": "Worker%d" % i, "unit_type": 0, "trait_id": "FAKE_TRAIT",
			"xp": -999, "voxels_destroyed": -50, "collapses_caused": -10, "favorited": true,
		})
	tox_e["crew_roster"] = {"employees": bad_emps, "next_id": 25}
	var bad_hist: Array = []
	for h_i: int in range(9):
		bad_hist.append({"run_sec": -100.0, "buildings_destroyed": -5, "largest_collapse": -20, "peak_sps": "NaN"})
	tox_e["ascension_history"] = bad_hist
	tox_e["equipment_owned"] = ["eq_bat_bell_ringer", "eq_FAKE_LEGENDARY"]
	var tox_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": tox_e})
	)
	var san_e: Dictionary = (tox_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var san_r: Dictionary = san_e.get("crew_roster", {}) as Dictionary
	var san_emps: Array = san_r.get("employees", []) as Array
	var fav_cnt: int = 0
	for em: Variant in san_emps:
		if em is Dictionary and bool((em as Dictionary).get("favorited", false)):
			fav_cnt += 1
	var san_hist: Array = san_e.get("ascension_history", []) as Array
	var san_eq: Array = san_e.get("equipment_owned", []) as Array
	_assert(
		bool(tox_val.get("valid", false))
		and san_emps.size() <= 12 and fav_cnt <= 3
		and san_hist.size() <= 5
		and san_eq.has("eq_bat_bell_ringer") and not san_eq.has("eq_FAKE_LEGENDARY"),
		"(s2) M22 Toxic crew_roster(<=12, fav<=3), ascension_history(<=5) & 18-gear allowlist sanitized cleanly"
	)

	# (s3) Pre-M22 save lacking crew_roster & ascension_history loads with 0 errors & empty defaults
	var pre_e: Dictionary = sim_s.economy.to_dict()
	pre_e.erase("crew_roster")
	pre_e.erase("ascension_history")
	var pre_payload: Dictionary = {
		"schema": 2, "saved_unix": float(now_i), "stage_number": 2,
		"material_tier": 1, "high_score": 500, "economy": pre_e,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_payload, now_i), "", true))
	var sim_pre := MockSim.new()
	var res_pre: Dictionary = SaveManagerScript.load_game(sim_pre, null)
	_assert(
		bool(res_pre.get("loaded", false))
		and sim_pre.economy.meta.crew_roster.get_roster().is_empty()
		and sim_pre.economy.meta.ascension_history.is_empty(),
		"(s3) Pre-M22 save missing crew_roster & ascension_history loads with clean empty defaults"
	)


# ==============================================================================
# (t) Milestone 26B Training Grounds Mastery Save Hardening & Ascension Persistence
# ==============================================================================
func _test_t_milestone26b_training_mastery_save_hardening() -> void:
	_reset_isolated()
	var now_i: int = int(Time.get_unix_time_from_system())

	# (t1) Round-trip of "training_grounds" & survival across Ascension
	var sim_t := MockSim.new()
	sim_t.economy.meta.training_mastery.merge_session_records({
		"bp_hits": 60, "bp_sweet_spots": 22, "bp_best_streak": 14, "bp_best_score": 4800,
		"derby_rounds_completed": 2, "derby_best_score": 11500, "derby_best_distance_ft": 472.5,
		"derby_best_voxels": 340, "derby_best_medal": 3,
	})
	sim_t.economy.scrap = 200_000_000.0
	sim_t.economy.lifetime_scrap = 200_000_000.0
	sim_t.economy.perform_ascension()
	SaveManagerScript.save_game(sim_t, null)

	var sim_t2 := MockSim.new()
	var load_t: Dictionary = SaveManagerScript.load_game(sim_t2, null)
	var tm2: Variant = sim_t2.economy.meta.training_mastery
	_assert(
		bool(load_t.get("loaded", false))
		and tm2.mastery_rank == 3 and tm2.bp_total_hits == 60
		and tm2.derby_best_medal == 3 and tm2.derby_best_score == 11500
		and is_equal_approx(tm2.derby_best_distance_ft, 472.5),
		"(t1) M26B training_grounds round-trips cleanly and survives Ascension (rank=%d hits=%d medal=%d)"
		% [tm2.mastery_rank, tm2.bp_total_hits, tm2.derby_best_medal]
	)

	# (t2) Toxic negative / NaN / absurdly tampered rank, medal & distance fields clamped cleanly
	var tox_e: Dictionary = sim_t.economy.to_dict()
	tox_e["training_grounds"] = {
		"bp_total_hits": -999,
		"bp_total_sweet_spots": "NaN",
		"bp_best_streak": -40,
		"bp_best_score": -100,
		"derby_rounds_completed": -5,
		"derby_best_score": 999999999999,
		"derby_best_distance_ft": 99999.0,
		"derby_best_voxels": -12,
		"derby_best_medal": 99,
		"mastery_rank": 99,
	}
	var tox_val: Dictionary = SaveManagerScript.validate_import_string(
		SaveManagerScript.export_save_string({"schema": 2, "saved_unix": float(now_i), "economy": tox_e})
	)
	var san_e: Dictionary = (tox_val.get("payload", {}) as Dictionary).get("economy", {}) as Dictionary
	var san_tg: Dictionary = san_e.get("training_grounds", {}) as Dictionary
	_assert(
		bool(tox_val.get("valid", false))
		and int(san_tg.get("bp_total_hits", -1)) == 0
		and int(san_tg.get("derby_best_medal", 99)) <= 3
		and float(san_tg.get("derby_best_distance_ft", 9999.0)) <= 2000.0
		and int(san_tg.get("mastery_rank", 99)) <= 5,
		"(t2) M26B Toxic training_grounds (neg/NaN/tampered rank/medal/dist) sanitized cleanly"
	)

	# (t3) Pre-M26B save missing training_grounds loads cleanly at Rank 0
	var pre_e: Dictionary = sim_t.economy.to_dict()
	pre_e.erase("training_grounds")
	var pre_payload: Dictionary = {
		"schema": 2, "saved_unix": float(now_i), "stage_number": 2,
		"material_tier": 1, "high_score": 500, "economy": pre_e,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(SaveManagerScript.wrap_envelope(pre_payload, now_i), "", true))
	var sim_pre := MockSim.new()
	var res_pre: Dictionary = SaveManagerScript.load_game(sim_pre, null)
	_assert(
		bool(res_pre.get("loaded", false))
		and sim_pre.economy.meta.training_mastery.mastery_rank == 0
		and sim_pre.economy.meta.training_mastery.bp_total_hits == 0,
		"(t3) Pre-M26B save missing training_grounds loads cleanly at Rank 0"
	)


# ==============================================================================
# Helpers
# ==============================================================================
func _make_signed_save_text(
	ascensions: int,
	lifetime_scrap: float,
	current_scrap: float,
	stage_num: int,
	ts_unix: int,
	ema_rate: float = 0.0
) -> String:
	var sim := MockSim.new()
	sim.stage_number = stage_num
	sim.economy.scrap = current_scrap
	sim.economy.run_scrap = current_scrap
	sim.economy.lifetime_scrap = maxf(current_scrap, lifetime_scrap)
	sim.economy.ema_scrap_per_sec = ema_rate
	sim.economy.total_ascensions = ascensions
	if ascensions > 0:
		sim.economy.ledger.grant_raw("permits", float(ascensions), "ascension")
		sim.economy.total_permits_earned = ascensions
	var econ_dict: Dictionary = sim.economy.to_dict()
	var payload: Dictionary = {
		"schema": SaveManagerScript.SAVE_SCHEMA_VERSION,
		"saved_unix": float(ts_unix),
		"stage_number": stage_num,
		"material_tier": 1,
		"high_score": 0,
		"highest_stage_cleared": maxi(0, stage_num - 1),
		"highest_post_asc_stage": 0,
		"first_clear_stages": {},
		"refinery_counts": {},
		"ledger": econ_dict.get("ledger", {}),
		"economy": econ_dict,
	}
	var env: Dictionary = SaveManagerScript.wrap_envelope(payload, ts_unix)
	return JSON.stringify(env, "", true)


func _write_signed_save(
	path: String,
	ascensions: int,
	lifetime_scrap: float,
	current_scrap: float,
	stage_num: int,
	ts_unix: int,
	ema_rate: float = 0.0
) -> void:
	_write_text(path, _make_signed_save_text(ascensions, lifetime_scrap, current_scrap, stage_num, ts_unix, ema_rate))


func _read_saved_scrap(path: String) -> float:
	var verified: Dictionary = SaveManagerScript.parse_and_verify(_read_text(path), true)
	if not bool(verified.get("valid", false)):
		return -1.0
	var payload: Dictionary = verified["payload"] as Dictionary
	var econ: Dictionary = payload["economy"] as Dictionary
	return float(econ.get("scrap", -1.0))


func _reset_isolated() -> void:
	SaveManagerScript.reset_save(null)


func _cleanup_test_dir() -> void:
	var abs_dir: String = ProjectSettings.globalize_path(TEST_DIR)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	var da: DirAccess = DirAccess.open(abs_dir)
	if da != null:
		da.list_dir_begin()
		var fname: String = da.get_next()
		while not fname.is_empty():
			if not da.current_is_dir():
				DirAccess.remove_absolute(abs_dir.path_join(fname))
			fname = da.get_next()
		da.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _write_text(path: String, text: String) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.flush()
		f.close()


func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var content: String = f.get_as_text()
	f.close()
	return content
