extends SceneTree

## Milestone 9 Cross-System Session, Mode Isolation & Persistence Test Suite
## Uses strictly preload() (cold headless -s safe), isolated temporary save path,
## and in-memory mock Steam Cloud store so real user://incremental_save.json is NEVER touched.
##
## Covers all 7 Cross-System Scenarios:
## 1. Closing the game during a Daily Challenge (disk + cloud zero contamination)
## 2. Autosaving during Replay Playback & Stop/Finish Restoration (manual + natural end-of-tape)
## 3. Entering & Exiting Challenges Halfway Through Demolition (exact Career & AutoForeman restore)
## 4. Ascending Immediately After Receiving Offline Rewards (idempotent 1x payout + persisted Ascension)
## 5. Switching Equipment During Automated Progression (live speed/crew/reserve/equipped_gear consistency)
## 6. Restoring Cloud Saves After a Temporary Game Mode (cloud wins, zero Daily mix, subsystems synced)
## 7. Custom .vox Stage Isolation (demolish + autosave blocked + exact Career restore)
## 8. Milestone 10 Character Mode Isolation & Live AutoForeman Swap Safety
## 9. Milestone 12 Mastery Trial Isolation & Victory Perk Commit
## 10. Milestone 12 3D Clubhouse Sandbox Isolation
## 11. Milestone 13 In-Game Stage Editor Test Isolation

const GameSimScript := preload("res://scripts/sim/game_sim.gd")
const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const SaveManagerScript := preload("res://scripts/incremental/save_manager.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")
const GameModeControllerScript := preload("res://scripts/session/game_mode_controller.gd")
const PersistenceCoordinatorScript := preload("res://scripts/session/persistence_coordinator.gd")
const ReplaySessionControllerScript := preload("res://scripts/session/replay_session_controller.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const StageEditorSessionScript := preload("res://scripts/sim/stage_editor_session.gd")

const DT: float = 1.0 / 120.0
const CROSS_SAVE_PATH := "user://qa_cross_system_isolated.json"

var _passed: int = 0
var _failed: int = 0


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		printerr("[FAIL] %s" % label)


func _init() -> void:
	print("=== Voxel Slugger Milestone 9 Cross-System Session & Isolation Test Suite ===")
	call_deferred("_run_all")


func _run_all() -> void:
	SaveManagerScript.set_save_path_override(CROSS_SAVE_PATH)
	SaveManagerScript.reset_save(null)

	var bridge := SteamBridgeScript.new()
	bridge.name = "MockSteamBridge"
	root.add_child(bridge)

	_test_1_close_during_daily_challenge(bridge)
	_test_2_autosave_during_replay_and_restore(bridge)
	_test_3_enter_exit_daily_mid_demolition(bridge)
	_test_4_ascend_immediately_after_offline_rewards(bridge)
	_test_5_switch_equipment_during_automated_progression(bridge)
	_test_6_restore_cloud_save_after_temporary_mode(bridge)
	_test_7_custom_vox_stage_isolation(bridge)
	_test_8_character_mode_isolation_and_auto_foreman(bridge)
	_test_9_mastery_trial_isolation_and_perk_commit(bridge)
	_test_10_clubhouse_3d_sandbox_isolation(bridge)
	_test_11_stage_editor_test_isolation(bridge)
	_test_12_batting_cage_career_isolation(bridge)
	_test_13_training_grounds_mastery_merge_and_career_isolation(bridge)

	bridge.clear_test_cloud_store()
	bridge.queue_free()
	await process_frame
	await process_frame

	SaveManagerScript.reset_save(null)
	SaveManagerScript.clear_save_path_override()

	print("=== Cross-System Test Results: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _reset_isolated_storage(bridge: SteamBridgeScript) -> void:
	SaveManagerScript.reset_save(null)
	bridge.set_test_cloud_store({})


func _seed_rich_career(sim: GameSimScript, stage_zero: int = 3, tier: int = 1) -> void:
	sim.load_incremental_stage(stage_zero, tier, 2, false)
	sim.economy.scrap = 4250000.0
	sim.economy.run_scrap = 4250000.0
	sim.economy.lifetime_scrap = 18500000.0
	sim.economy.add_core_shards(64)
	sim.economy.record_stage_clear(2, 0)
	sim.economy.ledger.grant_raw("essence", 240.0, "test")
	sim.economy.highest_stage_cleared = maxi(sim.economy.highest_stage_cleared, stage_zero + 1)
	sim.economy.plot_tier_unlocked = maxi(sim.economy.plot_tier_unlocked, tier)
	sim.try_buy_upgrade("crew_rookie_batter", 6)
	sim.try_buy_upgrade("crew_pitching_cannon", 4)
	sim.economy.grant_equipment("eq_bat_demo_order")
	sim.equip_item("eq_bat_demo_order")
	sim.score = 77777
	sim.high_score = 99999


func _break_all_cores(sim: GameSimScript) -> void:
	var slice: int = sim.grid.width * sim.grid.height
	for i: int in range(sim.grid.materials.size()):
		var m: int = sim.grid.materials[i]
		if m != 0 and VoxelPalettes._mat_kind[m] == VoxelTypes.BrickKind.CORE:
			var cz: int = i / slice
			var rem: int = i - cz * slice
			var cy: int = rem / sim.grid.width
			var cx: int = rem - cy * sim.grid.width
			sim.grid.damage_cell(Vector3i(cx, cy, cz), 255, true)


# ==============================================================================
# 1. Closing the game during a Daily Challenge
# ==============================================================================
func _test_1_close_during_daily_challenge(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	_seed_rich_career(sim, 3, 1)

	var expected_scrap: float = sim.economy.scrap
	var expected_stage: int = sim.stage_number
	var expected_shards: int = sim.economy.core_shards
	var expected_batters: int = sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER)
	var saved_initial: bool = persist.save_career(sim, bridge, true, false)

	# Enter Daily Challenge -> try autosave, direct SaveManager, Daily stage clear, and app close
	var d_res: Dictionary = mode_ctrl.enter_daily(sim, "2026-12-23")
	var in_daily: bool = bool(d_res.get("active", false)) and not mode_ctrl.can_persist_career() and sim.is_temporary_mode_active()
	sim.economy.scrap = 111.0
	sim.score = 555
	var auto_blocked: bool = not persist.tick_autosave(sim, bridge, 20.0, false, false)
	var direct_blocked: bool = not SaveManagerScript.save_game(sim, bridge)
	sim.phase = VoxelTypes.GamePhase.PLAYING
	_break_all_cores(sim)
	sim.step(DT)
	var close_blocked: bool = not persist.on_app_close(sim, bridge, false, true)

	# Reload fresh GameSim from disk and from cloud to prove 0 Daily contamination
	var sim_disk := GameSimScript.new()
	var disk_load: Dictionary = SaveManagerScript.load_game(sim_disk, null, false)
	var disk_ok: bool = (
		bool(disk_load.get("loaded", false))
		and is_equal_approx(sim_disk.economy.scrap, expected_scrap)
		and sim_disk.stage_number == expected_stage
		and sim_disk.economy.core_shards == expected_shards
		and sim_disk.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == expected_batters
		and not sim_disk.is_daily_challenge_active()
	)

	SaveManagerScript.reset_save(null) # Wipe local disk so load must pull from mock Steam Cloud
	var sim_cloud := GameSimScript.new()
	var cloud_load: Dictionary = SaveManagerScript.load_game(sim_cloud, bridge, false)
	var cloud_ok: bool = (
		bool(cloud_load.get("loaded", false))
		and str(cloud_load.get("source", "")) == "cloud"
		and is_equal_approx(sim_cloud.economy.scrap, expected_scrap)
		and sim_cloud.stage_number == expected_stage
		and sim_cloud.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == expected_batters
	)

	_assert(
		saved_initial and in_daily and auto_blocked and direct_blocked and close_blocked and disk_ok and cloud_ok,
		"Scenario 1 (Close during Daily): autosave/direct/close blocked; disk & cloud preserve 100%% Career state"
	)


# ==============================================================================
# 2. Autosaving during Replay Playback & Stop/Finish Restoration
# ==============================================================================
func _test_2_autosave_during_replay_and_restore(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var replay_sess := ReplaySessionControllerScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	_seed_rich_career(sim, 1, 0)

	# Record 24 live ticks (starts automatically on load_incremental_stage)
	sim.launch_serve()
	for _t: int in range(24):
		sim.step(DT)

	# Earn extra post-recording Career Scrap & buy extra upgrade BEFORE entering Replay
	sim.economy.scrap += 9000000.0
	sim.economy.run_scrap += 9000000.0
	sim.economy.lifetime_scrap += 9000000.0
	sim.try_buy_upgrade("crew_rookie_batter", 3)
	var post_rec_scrap: float = sim.economy.scrap
	var post_rec_batters: int = sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER)
	persist.save_career(sim, bridge, true, false)

	# Part A: Start Replay -> block autosave & mid-replay stage clear -> manual stop restores post-rec Career
	var start_res: Dictionary = replay_sess.toggle_replay(sim)
	var started_ok: bool = str(start_res.get("action", "")) == "started" and replay_sess.is_playing(sim)
	var autosave_blocked_mid: bool = not persist.tick_autosave(sim, bridge, 25.0, false, false)
	var direct_save_blocked_mid: bool = not SaveManagerScript.save_game(sim, bridge)
	sim.step(DT)
	_break_all_cores(sim)
	sim.step(DT)
	var stop_res: Dictionary = replay_sess.toggle_replay(sim)
	var manual_restore_ok: bool = (
		str(stop_res.get("action", "")) == "stopped"
		and mode_ctrl.is_career_mode()
		and is_equal_approx(sim.economy.scrap, post_rec_scrap)
		and sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == post_rec_batters
	)

	# Part B: Re-enter Replay -> run naturally to end-of-tape -> poll_playback_finished auto-restores Career
	var restart_res: Dictionary = replay_sess.toggle_replay(sim)
	var restarted_ok: bool = str(restart_res.get("action", "")) == "started"
	var auto_restored: bool = false
	for _pt: int in range(60):
		sim.step(DT)
		if replay_sess.poll_playback_finished(sim):
			auto_restored = true
			break
	var natural_restore_ok: bool = (
		restarted_ok and auto_restored and mode_ctrl.is_career_mode()
		and is_equal_approx(sim.economy.scrap, post_rec_scrap)
		and sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == post_rec_batters
	)

	# Verify disk & cloud saves still retain exact post-recording Career state
	var sim_verify := GameSimScript.new()
	SaveManagerScript.load_game(sim_verify, bridge, false)
	var persisted_ok: bool = (
		is_equal_approx(sim_verify.economy.scrap, post_rec_scrap)
		and sim_verify.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == post_rec_batters
	)

	_assert(
		started_ok and autosave_blocked_mid and direct_save_blocked_mid
		and manual_restore_ok and natural_restore_ok and persisted_ok,
		"Scenario 2 (Replay Autosave & Restore): autosave blocked mid-replay; manual stop & natural end-of-tape restore Career"
	)


# ==============================================================================
# 3. Entering & Exiting Challenges Halfway Through Demolition
# ==============================================================================
func _test_3_enter_exit_daily_mid_demolition(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	_seed_rich_career(sim, 3, 1) # Stage 4 (0-based 3)
	sim.economy.demolition_permits = 20
	sim.try_buy_prestige_node("pt_auto_foreman")
	sim.set_foreman_config({"enabled": true, "priority": "balls", "min_reserve_pct": 0.30})

	# Partially demolish Stage 4
	sim.launch_serve()
	var target_w: Vector3 = sim.grid.cell_to_world_center(Vector3i(sim.grid.width / 2, 6, sim.grid.depth / 2))
	sim.grid.carve_crater(target_w, 4.0, 24.0, VoxelTypes.Element.FIRE, 303)
	for _t: int in range(10):
		sim.step(DT)
	var career_stage: int = sim.stage_number
	var career_scrap: float = sim.economy.scrap
	var career_score: int = sim.score

	# Enter Daily -> demolish voxels in Daily -> exit mid-stage
	mode_ctrl.enter_daily(sim, "2026-12-23")
	sim.launch_serve()
	var daily_w: Vector3 = sim.grid.cell_to_world_center(Vector3i(sim.grid.width / 2, 6, sim.grid.depth / 2))
	sim.grid.carve_crater(daily_w, 4.5, 28.0, VoxelTypes.Element.LIGHTNING, 404)
	sim.economy.scrap = 42.0
	for _t: int in range(10):
		sim.step(DT)
	var exited: bool = mode_ctrl.exit_to_career(sim)

	var foreman_ok: bool = (
		sim.auto_foreman.enabled
		and sim.auto_foreman.priority == "balls"
		and is_equal_approx(sim.auto_foreman.min_reserve_pct, 0.30)
	)
	var next_save_ok: bool = persist.save_career(sim, bridge, true, false)
	_assert(
		exited and mode_ctrl.is_career_mode() and not sim.is_daily_challenge_active()
		and not sim.is_temporary_mode_active()
		and sim.stage_number == career_stage
		and is_equal_approx(sim.economy.scrap, career_scrap)
		and sim.score == career_score
		and foreman_ok and next_save_ok,
		"Scenario 3 (Mid-Demolition Daily Exit): exact Career + AutoForeman restored, flags cleared & next save succeeds"
	)


# ==============================================================================
# 4. Ascending Immediately After Receiving Offline Rewards
# ==============================================================================
func _test_4_ascend_immediately_after_offline_rewards(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var sim_seed := GameSimScript.new()
	sim_seed.load_incremental_stage(2, 1, 2, false)
	sim_seed.economy.scrap = 99500000.0
	sim_seed.economy.run_scrap = 99500000.0
	sim_seed.economy.lifetime_scrap = 99500000.0
	sim_seed.economy.add_core_shards(50)
	sim_seed.try_buy_upgrade("crew_rookie_batter", 25)
	sim_seed.try_buy_upgrade("crew_pitching_cannon", 15)
	sim_seed.economy.recompute_stats()
	# Set scrap right under 100M Ascension threshold so 2h offline pushes it cleanly over 100M!
	sim_seed.economy.scrap = 99500000.0
	sim_seed.economy.run_scrap = 99500000.0
	sim_seed.economy.lifetime_scrap = 99500000.0

	# Write signed v2 save backdated 2 hours ago using public SaveManager API
	SaveManagerScript.save_game(sim_seed, null)
	var raw_seed: String = FileAccess.get_file_as_string(CROSS_SAVE_PATH)
	var parsed_seed: Dictionary = SaveManagerScript.parse_and_verify(raw_seed, false)
	var payload: Dictionary = (parsed_seed["payload"] as Dictionary).duplicate(true)
	var backdated_ts: int = int(Time.get_unix_time_from_system()) - 7200
	var env_json: String = JSON.stringify(SaveManagerScript.wrap_envelope(payload, backdated_ts))
	var fa := FileAccess.open(CROSS_SAVE_PATH, FileAccess.WRITE)
	fa.store_string(env_json)
	fa.close()

	# Boot 1: load_on_boot applies 2h offline -> pushes over 100M -> immediately ascend_and_persist
	var mode1 := GameModeControllerScript.new()
	var persist1 := PersistenceCoordinatorScript.new(mode1)
	var sim1 := GameSimScript.new()
	var boot1: Dictionary = persist1.load_on_boot(sim1, bridge, false, true)
	var got_offline: bool = bool(boot1.get("loaded", false)) and float(boot1.get("offline_scrap", 0.0)) > 500000.0
	var asc_res: Dictionary = persist1.ascend_and_persist(sim1, bridge, false, true)
	var asc_ok: bool = bool(asc_res.get("ok", false)) and bool(asc_res.get("saved", false))
	var expected_permits: int = sim1.economy.demolition_permits
	var expected_asc: int = sim1.economy.total_ascensions

	# Boot 2 immediately after: reload from disk -> must persist Ascension & grant ZERO duplicate offline payout
	var mode2 := GameModeControllerScript.new()
	var persist2 := PersistenceCoordinatorScript.new(mode2)
	var sim2 := GameSimScript.new()
	var boot2: Dictionary = persist2.load_on_boot(sim2, bridge, false, true)
	var no_double_offline: bool = is_equal_approx(float(boot2.get("offline_scrap", -1.0)), 0.0)
	var asc_persisted: bool = (
		sim2.economy.total_ascensions == expected_asc and expected_asc >= 1
		and sim2.economy.demolition_permits == expected_permits and expected_permits >= 1
		and not is_nan(sim2.economy.scrap) and not is_nan(sim2.economy.lifetime_scrap)
	)
	_assert(
		got_offline and asc_ok and no_double_offline and asc_persisted,
		"Scenario 4 (Ascend After Offline): 2h offline (+%.0f) -> Ascended (%d asc, %d prm) -> 2nd boot 0 double-claim"
		% [float(boot1.get("offline_scrap", 0.0)), expected_asc, expected_permits]
	)


# ==============================================================================
# 5. Switching Equipment During Automated Progression
# ==============================================================================
func _test_5_switch_equipment_during_automated_progression(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	sim.load_incremental_stage(0, 0, 1, false)
	sim.economy.demolition_permits = 50
	sim.economy.total_permits_earned = 50
	sim.try_buy_prestige_node("pt_auto_foreman")
	sim.economy.scrap = 500000.0
	sim.economy.run_scrap = 500000.0
	sim.economy.lifetime_scrap = 500000.0
	sim.try_buy_upgrade("crew_rookie_batter", 5)
	sim.try_buy_upgrade("crew_pitching_cannon", 4)
	sim.try_buy_upgrade("upg_max_balls", 9)
	sim.economy.grant_equipment("eq_boots_steel_toe")
	sim.economy.grant_equipment("eq_boots_aftershock")
	sim.economy.grant_equipment("eq_helmet_foremans_crown")
	sim.economy.grant_equipment("eq_bat_demo_order")
	sim.unequip_slot("boots")
	sim.unequip_slot("helmet")
	sim.unequip_slot("bat")
	sim.set_foreman_config({"enabled": true, "priority": "crew", "min_reserve_pct": 0.25})

	var base_sps: float = sim.economy.get_idle_crew_scrap_per_sec(sim.material_tier)
	sim.phase = VoxelTypes.GamePhase.PLAYING
	for i: int in range(10):
		sim.balls[i].active = true
		sim.balls[i].pos = Vector3(lerpf(-5.0, 5.0, float(i) / 9.0), 4.0, -8.0)
		sim.balls[i].prev_pos = sim.balls[i].pos
		sim.balls[i].speed = 24.0
		sim.balls[i].vel = Vector3(0.0, 0.5, -24.0)

	var spd_cleats: float = 0.0
	var spd_aftershock: float = 0.0
	var sps_crown: float = 0.0
	var spd_unequipped: float = 0.0
	var reserve_breached: bool = false
	for tick: int in range(240):
		if tick == 20:
			sim.equip_item("eq_boots_steel_toe")
			spd_cleats = sim.player.move_speed_mult
		elif tick == 60:
			sim.equip_item("eq_helmet_foremans_crown")
			sps_crown = sim.economy.get_idle_crew_scrap_per_sec(sim.material_tier)
		elif tick == 100:
			sim.equip_item("eq_bat_demo_order")
			sim.equip_item("eq_boots_aftershock")
			spd_aftershock = sim.player.move_speed_mult
		elif tick == 160:
			sim.unequip_slot("boots")
			spd_unequipped = sim.player.move_speed_mult
		elif tick == 200:
			sim.equip_item("eq_boots_aftershock")
		var scrap_before_tick: float = sim.economy.scrap
		sim.phase = VoxelTypes.GamePhase.PLAYING
		var evs: Array[Dictionary] = sim.step(DT)
		for ev: Dictionary in evs:
			if str(ev.get("type", "")) == "foreman_auto_buy":
				if sim.economy.scrap < scrap_before_tick * 0.24:
					reserve_breached = true

	persist.save_career(sim, bridge, true, false)
	var sim_re := GameSimScript.new()
	SaveManagerScript.load_game(sim_re, bridge, false)
	var gear_persisted: bool = (
		sim_re.economy.get_equipped_item("boots") == "eq_boots_aftershock"
		and sim_re.economy.get_equipped_item("helmet") == "eq_helmet_foremans_crown"
		and sim_re.economy.get_equipped_item("bat") == "eq_bat_demo_order"
	)
	_assert(
		spd_cleats >= 1.09 and spd_aftershock >= 1.14 and is_equal_approx(spd_unequipped, 1.0)
		and sps_crown > base_sps * 1.30 and not reserve_breached and gear_persisted,
		"Scenario 5 (Gear Swap During Auto-Progression): cleats=%.2fx aftershock=%.2fx unequip=%.2fx crownSPS=%.1f>%.1f reserveOK=%s"
		% [spd_cleats, spd_aftershock, spd_unequipped, sps_crown, base_sps, str(not reserve_breached)]
	)


# ==============================================================================
# 6. Restoring Cloud Saves After a Temporary Game Mode
# ==============================================================================
func _test_6_restore_cloud_save_after_temporary_mode(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	# Seed lower local Career save
	var sim_local := GameSimScript.new()
	sim_local.load_incremental_stage(1, 0, 1, false)
	sim_local.economy.scrap = 50000.0
	sim_local.economy.run_scrap = 50000.0
	sim_local.economy.lifetime_scrap = 50000.0
	SaveManagerScript.save_game(sim_local, null)

	# Seed higher-progression Career save directly in mock Steam Cloud
	var sim_cloud_src := GameSimScript.new()
	_seed_rich_career(sim_cloud_src, 4, 2)
	sim_cloud_src.economy.demolition_permits = 40
	sim_cloud_src.try_buy_prestige_node("pt_auto_foreman")
	sim_cloud_src.set_foreman_config({"enabled": true, "priority": "elemental", "min_reserve_pct": 0.40})
	sim_cloud_src.economy.grant_equipment("eq_boots_aftershock")
	sim_cloud_src.equip_item("eq_boots_aftershock")
	var cloud_scrap: float = sim_cloud_src.economy.scrap
	var cloud_enc: String = SaveManagerScript.export_from_sim(sim_cloud_src)
	var cloud_val: Dictionary = SaveManagerScript.validate_import_string(cloud_enc)
	var cloud_payload: Dictionary = cloud_val["payload"] as Dictionary
	bridge.save_cloud_json(SaveManagerScript.SAVE_FILENAME, JSON.stringify(SaveManagerScript.wrap_envelope(cloud_payload)))

	# Enter Daily Challenge on local sim -> exit -> reconcile_cloud_after_mode_exit()
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	mode_ctrl.enter_daily(sim_local, "2026-12-23")
	sim_local.economy.scrap = 77.0
	var rec_res: Dictionary = persist.reconcile_cloud_after_mode_exit(sim_local, bridge)
	var cloud_won: bool = (
		bool(rec_res.get("loaded", false))
		and str(rec_res.get("source", "")) == "cloud"
		and mode_ctrl.is_career_mode()
		and not sim_local.is_daily_challenge_active()
		and is_equal_approx(sim_local.economy.scrap, cloud_scrap)
		and sim_local.auto_foreman.enabled
		and sim_local.auto_foreman.priority == "elemental"
		and sim_local.player.move_speed_mult >= 1.14
		and sim_local.workers.crew.size() > 0
	)
	_assert(
		cloud_won,
		"Scenario 6 (Cloud Restore After Temp Mode): cloud Career won (scrap=%.0f), Daily cleared, Foreman/Player/Workers synced"
		% sim_local.economy.scrap
	)


# ==============================================================================
# 7. Custom .vox Stage Isolation
# ==============================================================================
func _test_7_custom_vox_stage_isolation(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	_seed_rich_career(sim, 2, 1)
	sim.economy.record_stage_clear(1, 0)
	sim.economy.record_stage_personal_best(1, 12.5)
	var career_stage: int = sim.stage_number
	var career_scrap: float = sim.economy.scrap
	var career_rec_count: int = sim.economy.stage_records.size()
	persist.save_career(sim, bridge, true, false)

	var sample_vox: PackedByteArray = CustomStageLoaderScript.create_sample_custom_vox_bytes()
	var enter_res: Dictionary = mode_ctrl.enter_custom_vox_bytes(sim, sample_vox, "QA Isolated Fort")
	var entered_ok: bool = bool(enter_res.get("ok", false)) and mode_ctrl.get_mode() == GameModeControllerScript.Mode.CUSTOM_STAGE
	sim.launch_serve()
	_break_all_cores(sim)
	sim.step(DT)
	sim.economy.scrap = 9.0
	var save_blocked: bool = not persist.tick_autosave(sim, bridge, 25.0, false, false) and not SaveManagerScript.save_game(sim, bridge)
	var exited: bool = mode_ctrl.exit_to_career(sim)

	var sim_disk := GameSimScript.new()
	SaveManagerScript.load_game(sim_disk, null, false)
	_assert(
		entered_ok and save_blocked and exited and mode_ctrl.is_career_mode()
		and sim.stage_number == career_stage
		and is_equal_approx(sim.economy.scrap, career_scrap)
		and sim.economy.stage_records.size() == career_rec_count
		and is_equal_approx(sim_disk.economy.scrap, career_scrap)
		and sim_disk.stage_number == career_stage,
		"Scenario 7 (Custom .vox Isolation): custom stage demolished & autosave blocked; Career stage/records/save 100%% untouched"
	)


# ==============================================================================
# 8. Milestone 10 Character Mode Isolation & Live AutoForeman Swap Safety
# ==============================================================================
func _test_8_character_mode_isolation_and_auto_foreman(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var replay_ctrl := ReplaySessionControllerScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	_seed_rich_career(sim, 10, 2)
	sim.economy.highest_stage_cleared = 10
	sim.economy.total_ascensions = 1
	sim.economy.demolition_permits = 30
	sim.economy.ledger.grant_raw("relics", 300.0, "test")
	var relics_start: float = sim.economy.ledger.get_balance("relics")
	persist.save_career(sim, bridge, true, false)

	# 8a) Daily Challenge blocks character unlock & loadout mutations
	mode_ctrl.enter_daily(sim, "2026-12-23")
	var daily_blocked: bool = not mode_ctrl.can_modify_career_loadout() and not sim.try_unlock_character("bulldozer")
	mode_ctrl.exit_to_career(sim)

	# 8b) Replay Playback blocks character unlock & loadout mutations
	sim.launch_serve()
	for _t: int in range(15):
		sim.step(DT)
	var rep_start: Dictionary = replay_ctrl.toggle_replay(sim)
	var replay_blocked: bool = (
		str(rep_start.get("action", "")) == "started"
		and not mode_ctrl.can_modify_career_loadout()
		and not sim.try_unlock_character("bulldozer")
	)
	replay_ctrl.toggle_replay(sim)

	# 8c) Custom .vox blocks character unlock & loadout mutations
	var sample_vox: PackedByteArray = CustomStageLoaderScript.create_sample_custom_vox_bytes()
	mode_ctrl.enter_custom_vox_bytes(sim, sample_vox, "QA Char Isolation")
	var vox_blocked: bool = not mode_ctrl.can_modify_career_loadout() and not sim.try_unlock_character("bulldozer")
	mode_ctrl.exit_to_career(sim)

	var career_untouched: bool = (
		is_equal_approx(sim.economy.ledger.get_balance("relics"), relics_start)
		and sim.economy.characters_unlocked == ["slugger"]
		and sim.economy.active_character_id == "slugger"
	)

	# 8d) Unlock & swap all 4 characters live during active AutoForeman progression
	sim.try_buy_prestige_node("pt_auto_foreman")
	sim.set_foreman_config({"enabled": true, "priority": "balanced", "auto_refine": false, "auto_stage_advance": false, "min_reserve_pct": 0.30})
	sim.economy.scrap = 500000.0
	sim.economy.run_scrap = 500000.0
	var u1: bool = sim.try_unlock_character("bulldozer")
	var u2: bool = sim.try_unlock_character("ace")
	var u3: bool = sim.try_unlock_character("alchemist")
	var spd_bull: float = 0.0
	var spd_ace: float = 0.0
	var arch_alch: int = -1
	var reserve_breached: bool = false
	for tick: int in range(180):
		if tick == 20:
			sim.select_character("bulldozer")
			spd_bull = sim.player.move_speed_mult
		elif tick == 70:
			sim.select_character("ace")
			spd_ace = sim.player.move_speed_mult
		elif tick == 120:
			sim.select_character("alchemist")
			arch_alch = sim.weapon.archetype
		var scrap_before: float = sim.economy.scrap
		sim.phase = VoxelTypes.GamePhase.PLAYING
		for ev: Dictionary in sim.step(DT):
			if str(ev.get("type", "")) == "foreman_auto_buy":
				if sim.economy.scrap < scrap_before * 0.29:
					reserve_breached = true

	persist.save_career(sim, bridge, true, false)
	var sim_re := GameSimScript.new()
	SaveManagerScript.load_game(sim_re, bridge, false)
	var persisted_ok: bool = (
		sim_re.economy.characters_unlocked.size() == 4
		and sim_re.economy.active_character_id == "alchemist"
	)
	_assert(
		daily_blocked and replay_blocked and vox_blocked and career_untouched
		and u1 and u2 and u3 and absf(spd_bull - 0.88) < 0.02 and absf(spd_ace - 1.12) < 0.02
		and arch_alch == VoxelTypes.WeaponArchetype.GAUNTLETS
		and not reserve_breached and persisted_ok,
		"Scenario 8 (M10 Character Mode Isolation & Foreman Swap): temp modes blocked, live swaps (0.88x/1.12x/arch=%d) safe & persisted"
		% arch_alch
	)


# ==============================================================================
# 9. Milestone 12 Mastery Trial Isolation & Victory Perk Commit
# ==============================================================================
func _test_9_mastery_trial_isolation_and_perk_commit(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	_seed_rich_career(sim, 4, 1)
	sim.economy.total_ascensions = 1
	var career_scrap: float = sim.economy.scrap
	var career_stage: int = sim.stage_number
	var career_batters: int = sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER)
	persist.save_career(sim, bridge, true, false)

	# 9a) Enter Lone Slugger trial -> crew stripped inside trial, autosave/direct save blocked -> abandon restores exact Career
	var enter_res: Dictionary = mode_ctrl.enter_mastery_trial(sim, "trial_lone_slugger")
	var entered_ok: bool = (
		bool(enter_res.get("ok", false))
		and mode_ctrl.get_mode() == GameModeControllerScript.Mode.MASTERY_TRIAL
		and sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == 0
	)
	sim.economy.scrap = 13.0
	var save_blocked: bool = (
		not persist.tick_autosave(sim, bridge, 25.0, false, false)
		and not SaveManagerScript.save_game(sim, bridge)
	)
	var abandoned_ok: bool = mode_ctrl.exit_to_career(sim)
	var restored_exact: bool = (
		mode_ctrl.is_career_mode()
		and not sim.trials.active
		and is_equal_approx(sim.economy.scrap, career_scrap)
		and sim.stage_number == career_stage
		and sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == career_batters
		and not sim.economy.is_trial_completed("trial_lone_slugger")
	)

	# 9b) Re-enter & complete via complete_mastery_trial_and_exit() -> Career restored FIRST, permanent Perk committed & saved!
	mode_ctrl.enter_mastery_trial(sim, "trial_lone_slugger")
	sim.economy.scrap = 1.0
	var committed: bool = mode_ctrl.complete_mastery_trial_and_exit(sim, "trial_lone_slugger")
	var saved_after: bool = persist.save_career(sim, bridge, true, false)
	var sim_disk := GameSimScript.new()
	SaveManagerScript.load_game(sim_disk, bridge, false)
	_assert(
		entered_ok and save_blocked and abandoned_ok and restored_exact
		and committed and saved_after and mode_ctrl.is_career_mode()
		and is_equal_approx(sim.economy.scrap, career_scrap)
		and sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == career_batters
		and sim.economy.is_trial_completed("trial_lone_slugger")
		and sim_disk.economy.is_trial_completed("trial_lone_slugger")
		and is_equal_approx(sim_disk.economy.scrap, career_scrap),
		"Scenario 9 (M12 Mastery Trial Isolation & Perk Commit): mid-trial saves blocked, abandon restores Career, victory commits Perk Badge cleanly"
	)


# ==============================================================================
# 10. Milestone 12 3D Clubhouse Sandbox Isolation
# ==============================================================================
func _test_10_clubhouse_3d_sandbox_isolation(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	_seed_rich_career(sim, 3, 1)
	var career_scrap: float = sim.economy.scrap
	var career_stage: int = sim.stage_number
	persist.save_career(sim, bridge, true, false)

	var enter_ch: Dictionary = mode_ctrl.enter_clubhouse_sandbox(sim)
	var entered_ok: bool = (
		bool(enter_ch.get("ok", false))
		and mode_ctrl.get_mode() == GameModeControllerScript.Mode.CLUBHOUSE_SANDBOX
		and not mode_ctrl.can_modify_career_loadout()
	)
	# Swing at DPS dummy repeatedly & try corrupting sandbox scrap -> autosave/save must be blocked
	for _i: int in range(5):
		sim.dps_dummy.hit_dummy(sim, 1.0, true)
		sim.dps_dummy.step(0.1)
	var hits_recorded: int = sim.dps_dummy.total_hits
	sim.economy.scrap = 42.0
	var save_blocked: bool = (
		not persist.tick_autosave(sim, bridge, 25.0, false, false)
		and not SaveManagerScript.save_game(sim, bridge)
	)
	var exited_ok: bool = mode_ctrl.exit_to_career(sim)
	var sim_disk := GameSimScript.new()
	SaveManagerScript.load_game(sim_disk, bridge, false)
	_assert(
		entered_ok and hits_recorded == 5 and save_blocked and exited_ok
		and mode_ctrl.is_career_mode()
		and sim.stage_number == career_stage
		and is_equal_approx(sim.economy.scrap, career_scrap)
		and sim_disk.stage_number == career_stage
		and is_equal_approx(sim_disk.economy.scrap, career_scrap),
		"Scenario 10 (M12 3D Clubhouse Sandbox Isolation): dummy hits=%d, autosave blocked, Career save/stage 100%% untouched"
		% hits_recorded
	)


# ==============================================================================
# 11. Milestone 13 In-Game Stage Editor Test Isolation
# ==============================================================================
func _test_11_stage_editor_test_isolation(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	_seed_rich_career(sim, 3, 1)
	sim.economy.record_stage_clear(1, 0)
	sim.economy.record_stage_personal_best(1, 14.2)
	var career_stage: int = sim.stage_number
	var career_scrap: float = sim.economy.scrap
	var career_rec_count: int = sim.economy.stage_records.size()
	persist.save_career(sim, bridge, true, false)

	var sess := StageEditorSessionScript.new(true)
	sess.set_x_mirror(true)
	sess.paint_at(Vector3i(8, 4, 12))
	var vox_bytes: PackedByteArray = sess.export_vox_bytes()
	var enter_res: Dictionary = mode_ctrl.enter_editor_test(sim, vox_bytes, "QA Editor Test")
	var entered_ok: bool = (
		bool(enter_res.get("ok", false))
		and mode_ctrl.get_mode() == GameModeControllerScript.Mode.EDITOR_TEST
		and not mode_ctrl.can_persist_career()
		and not mode_ctrl.can_modify_career_loadout()
	)
	sim.launch_serve()
	_break_all_cores(sim)
	sim.step(DT)
	sim.economy.scrap = 7.0
	var autosave_blocked: bool = not persist.tick_autosave(sim, bridge, 25.0, false, false)
	var direct_save_blocked: bool = not SaveManagerScript.save_game(sim, bridge)
	persist.on_app_close(sim, bridge, false)
	var exited_ok: bool = mode_ctrl.exit_to_career(sim)

	var sim_disk := GameSimScript.new()
	SaveManagerScript.load_game(sim_disk, null, false)
	var sim_cloud := GameSimScript.new()
	SaveManagerScript.load_game(sim_cloud, bridge, false)
	_assert(
		entered_ok and autosave_blocked and direct_save_blocked and exited_ok
		and mode_ctrl.is_career_mode()
		and sim.stage_number == career_stage
		and is_equal_approx(sim.economy.scrap, career_scrap)
		and sim.economy.stage_records.size() == career_rec_count
		and sim_disk.stage_number == career_stage
		and is_equal_approx(sim_disk.economy.scrap, career_scrap)
		and sim_cloud.stage_number == career_stage
		and is_equal_approx(sim_cloud.economy.scrap, career_scrap),
		"Scenario 11 (M13 Stage Editor Test Isolation): editor .vox demolished, autosave/direct/close blocked; Career disk & cloud 100%% untouched"
	)


# ==============================================================================
# 12. Milestone 20 Batting Cage Career Isolation
# ==============================================================================
func _test_12_batting_cage_career_isolation(bridge: SteamBridgeScript) -> void:
	_reset_isolated_storage(bridge)
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new(mode_ctrl)
	var sim := GameSimScript.new()
	_seed_rich_career(sim, 3, 1)
	sim.economy.grant_equipment("eq_boots_aftershock")
	sim.equip_item("eq_boots_aftershock")
	sim.economy.collection.record_synergy("THERMAL_FRACTURE")
	var career_stage: int = sim.stage_number
	var career_scrap: float = sim.economy.scrap
	var career_syn_cnt: int = sim.economy.collection.synergies_discovered.size()
	persist.save_career(sim, bridge, true, false)

	var enter_res: Dictionary = mode_ctrl.enter_batting_cage(sim, 0)
	var entered_ok: bool = (
		bool(enter_res.get("ok", false))
		and mode_ctrl.get_mode() == GameModeControllerScript.Mode.BATTING_CAGE
		and sim.batting_cage.active
		and not mode_ctrl.can_persist_career()
	)
	sim.batting_cage.set_unlimited_balls(true)
	sim.batting_cage.set_slow_mo(0.5)
	for _t: int in range(30):
		sim.step(DT)
	# Attempt sandbox mutations (synergy trigger, gear unequip, scrap corruption)
	var syn_evs: Array[Dictionary] = []
	var b0 := sim.balls[0]
	b0.active = true; b0.overcharged = true
	sim.synergies.process_impact(sim, b0, Vector3i(32, 8, 40), sim.grid.cell_to_world_center(Vector3i(32, 8, 40)), BalanceConfigScript.ELEM_VOID, "void_singularity", syn_evs, sim._ingestor)
	sim.unequip_slot("boots")
	sim.economy.scrap = 13.0
	var autosave_blocked: bool = not persist.tick_autosave(sim, bridge, 25.0, false, false)
	var direct_save_blocked: bool = not SaveManagerScript.save_game(sim, bridge)
	persist.on_app_close(sim, bridge, false)

	var exited_ok: bool = mode_ctrl.exit_to_career(sim)
	var post_save_ok: bool = persist.save_career(sim, bridge, true, false)
	var sim_disk := GameSimScript.new()
	SaveManagerScript.load_game(sim_disk, null, false)
	_assert(
		entered_ok and autosave_blocked and direct_save_blocked and exited_ok and post_save_ok
		and mode_ctrl.is_career_mode()
		and not sim.batting_cage.active
		and is_equal_approx(sim.batting_cage.slow_mo_scale, 1.0)
		and sim.stage_number == career_stage
		and is_equal_approx(sim.economy.scrap, career_scrap)
		and sim.economy.get_equipped_item("boots") == "eq_boots_aftershock"
		and sim.economy.collection.synergies_discovered.size() == career_syn_cnt
		and is_equal_approx(sim_disk.economy.scrap, career_scrap)
		and sim_disk.stage_number == career_stage,
		"Scenario 12 (M20 Batting Cage Career Isolation): slow-mo/unlim/synergy/gear sandboxed; Career save, gear & synergies 100%% untouched"
	)


# ==============================================================================
# Scenario 13: M26B Training Grounds Mastery Merge + 100% Career Isolation
# ==============================================================================
func _test_13_training_grounds_mastery_merge_and_career_isolation(bridge: Node) -> void:
	SaveManagerScript.reset_save(null)
	var sim := GameSimScript.new()
	var mode_ctrl := GameModeControllerScript.new()
	var persist := PersistenceCoordinatorScript.new()

	sim.load_incremental_stage(2, 0, 1, false)
	sim.economy.scrap = 5000.0
	sim.economy.run_scrap = 5000.0
	sim.economy.lifetime_scrap = 5000.0
	sim.economy.levels["crew_rookie_batter"] = 2
	sim.economy.recompute_stats()
	var career_stage: int = sim.stage_number
	var career_scrap: float = sim.economy.scrap
	var career_crew: int = sim.economy.get_total_crew_count()

	# 1) Pure Demolition Lab visit must leave TrainingMastery completely untouched
	mode_ctrl.enter_batting_cage(sim, 0, 2)
	sim.economy.scrap = 999999.0
	mode_ctrl.exit_to_career(sim)
	var lab_untouched_ok: bool = (
		sim.economy.meta.training_mastery.mastery_rank == 0
		and sim.economy.meta.training_mastery.bp_total_hits == 0
		and is_equal_approx(sim.economy.scrap, career_scrap)
	)

	# 2) Training Grounds Practice/Derby visit merges Mastery & unlocks "gold_bullion" while keeping Career 100% isolated
	mode_ctrl.enter_batting_cage(sim, 0, 0)
	sim.batting_cage.activities.bp_hits = 52
	sim.batting_cage.activities.bp_sweet_spots = 20
	sim.batting_cage.activities.bp_best_streak = 12
	sim.batting_cage.activities.derby_best_medal = 3
	sim.batting_cage.activities.derby_best_score = 12400
	sim.economy.scrap = 777777.0
	sim.economy.levels["crew_rookie_batter"] = 99
	mode_ctrl.exit_to_career(sim)
	var merge_info: Dictionary = mode_ctrl.get_last_training_merge()
	persist.save_career(sim, bridge, true, false)

	var tm := sim.economy.meta.training_mastery
	_assert(
		lab_untouched_ok
		and mode_ctrl.is_career_mode()
		and sim.stage_number == career_stage
		and is_equal_approx(sim.economy.scrap, career_scrap)
		and sim.economy.get_total_crew_count() == career_crew
		and tm.mastery_rank == 3 and tm.bp_total_hits == 52 and tm.derby_best_medal == 3
		and sim.economy.meta.unlocked_trails.has("gold_bullion")
		and int(merge_info.get("new_rank", 0)) == 3,
		"Scenario 13 (M26B Training Grounds Mastery Merge & Career Isolation): Lab untouched, BP/Derby merged Rank=3 + gold_bullion, Career Scrap/Stage/Crew 100%% isolated"
	)
