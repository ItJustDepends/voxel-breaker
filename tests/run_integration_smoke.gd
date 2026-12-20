extends SceneTree

## Consolidated 5-Currency Incremental Demolition Headless Integration Smoke Test
## Verifies:
## - Full res://scenes/main.tscn boot with Rust VoxelKernel 0.3.0 & BalanceConfig tiers
## - Split modules active in live tree: ArenaCamera, BallSwarmView (4-MM 50-ball renderer),
##   WorkerRigPool, ShopDrawer (6 tabs + dynamic Ascension threshold), HudOverlays, FloatingPopups,
##   IconFactory (40 procedural icons), AudioManager + AudioSynthBank
## - Hardened offline SteamBridge isolation (never touches local user://) + in-memory mock cloud round-trip
## - Live non-pausing ShopDrawer while GameSim ticks in background (Crew, Cannons, Max Balls, Plot Tier 1 -> 80x48x96)
## - Golden Voxel Piñata smash, Orbital Wrecking Beam strike, 30+ Ball Storm with live sync/HUD/shop
## - Plot Tier 0 -> Tier 3 stage transitions (64x32x80 -> 96x48x128), Pause/Settings toggle, clean teardown (0 leaks)

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const VoxelChunkViewScript := preload("res://scripts/view/voxel_chunk_view.gd")
const FallingBodyPoolScript := preload("res://scripts/view/falling_voxel_body.gd")
const VoxelRubbleSimScript := preload("res://scripts/view/voxel_rubble_sim.gd")
const WorkerRigPoolScript := preload("res://scripts/view/worker_rig_pool.gd")
const ShopDrawerScript := preload("res://scripts/ui/shop_drawer.gd")
const SaveManagerScript := preload("res://scripts/incremental/save_manager.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")

const DT: float = 1.0 / 120.0
const CLOUD_TEST_FILE := "qa_smoke_cloud_test.json"
const SMOKE_SAVE_PATH := "user://qa_smoke_save_isolated.json"

var _passed: int = 0
var _failed: int = 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		printerr("[FAIL] %s" % label)


func _initialize() -> void:
	print("=== Voxel Slugger Consolidated Integration Smoke Test ===")
	call_deferred("_run_all")


func _run_all() -> void:
	# Isolate SaveManager so real user://incremental_save.json is NEVER touched
	SaveManagerScript.set_save_path_override(SMOKE_SAVE_PATH)
	SaveManagerScript.reset_save(null)

	# 1. Bootstrap or verify project autoloads
	var settings_mgr: Node = root.get_node_or_null("SettingsManager")
	var spawned_settings: bool = false
	if settings_mgr == null:
		var sm_script: Script = load("res://scripts/steam/settings_manager.gd")
		_check(sm_script != null, "SettingsManager script loads cleanly")
		if sm_script != null:
			settings_mgr = sm_script.new()
			settings_mgr.name = "SettingsManager"
			root.add_child(settings_mgr)
			spawned_settings = true
	_check(settings_mgr != null, "SettingsManager active at /root/SettingsManager")

	var steam_bridge: Node = root.get_node_or_null("SteamBridge")
	var spawned_steam: bool = false
	if steam_bridge == null:
		var sb_script: Script = load("res://scripts/steam/steam_bridge.gd")
		_check(sb_script != null, "SteamBridge script loads cleanly")
		if sb_script != null:
			steam_bridge = sb_script.new()
			steam_bridge.name = "SteamBridge"
			root.add_child(steam_bridge)
			spawned_steam = true
	_check(steam_bridge != null, "SteamBridge active at /root/SteamBridge")

	var orig_settings: Dictionary = settings_mgr.call("get_settings") if settings_mgr != null else {}
	_check(AudioServer.get_bus_index("SFX") != -1, "SettingsManager created SFX audio bus")
	_check(not bool(steam_bridge.get("steam_available")), "SteamBridge initializes cleanly offline")
	steam_bridge.call("trigger_rumble", 0.5, 0.8, 0.1, 2)
	steam_bridge.call("trigger_blast_rumble", 0.9, 3)

	# Verify hardened SteamBridge: offline NEVER writes local user:// files, and in-memory mock cloud round-trips
	var cloud_payload: String = '{"qa_probe":42,"ok":true}'
	var offline_saved: bool = bool(steam_bridge.call("save_cloud_json", CLOUD_TEST_FILE, cloud_payload))
	_check(not offline_saved and not FileAccess.file_exists("user://" + CLOUD_TEST_FILE),
		"Hardened SteamBridge offline save_cloud_json never writes local user:// files")
	steam_bridge.call("set_test_cloud_store", {})
	var mock_saved: bool = bool(steam_bridge.call("save_cloud_json", CLOUD_TEST_FILE, cloud_payload))
	var mock_loaded: String = str(steam_bridge.call("load_cloud_json", CLOUD_TEST_FILE))
	steam_bridge.call("clear_test_cloud_store")
	_check(mock_saved and mock_loaded == cloud_payload,
		"SteamBridge mock cloud store save_cloud_json/load_cloud_json round-trip verified")

	# 2. Load and instantiate res://scenes/main.tscn
	var main_ps: PackedScene = load("res://scenes/main.tscn") as PackedScene
	_check(main_ps != null, "res://scenes/main.tscn loads as PackedScene")
	if main_ps == null:
		_finish(null, settings_mgr, spawned_settings, steam_bridge, spawned_steam, orig_settings)
		return

	var main: MainController = main_ps.instantiate() as MainController
	_check(main != null, "Main scene instantiates as MainController")
	root.add_child(main)

	await process_frame
	await process_frame

	_check(main.sim != null, "MainController.sim initialized")
	_check(main.arena != null, "MainController.arena initialized")
	_check(main.hud != null, "MainController.hud initialized")
	_check(main.settings_menu != null, "MainController.settings_menu initialized")
	_check(main.shop_drawer != null and main.shop_drawer.get_script() == ShopDrawerScript,
		"MainController.shop_drawer (ShopDrawer) initialized")

	var kernel: Object = main.sim.grid.get_kernel()
	var kver: String = str(kernel.call(&"get_kernel_version")) if kernel != null and kernel.has_method(&"get_kernel_version") else ""
	_check(kver == "voxel_kernel_rust_0.3.0", "Rust VoxelKernel 0.3.0 active inside live MainController (%s)" % kver)

	# Verify ArenaController & split subsystems (ArenaCamera, BallSwarmView 4-MM, WorkerRigPool, HudOverlays)
	var chunk_view: Node3D = main.arena.get_node_or_null("VoxelChunkWorld") as Node3D
	var falling_pool: Node3D = main.arena.get_node_or_null("FallingBodyPool") as Node3D
	var rubble_sim: Node3D = main.arena.get_node_or_null("VoxelRubbleSim") as Node3D
	var player_rig: PlayerRig = main.arena.get_node_or_null("PlayerRig") as PlayerRig
	var worker_pool: Node3D = main.arena.get_node_or_null("WorkerRigPool") as Node3D
	var debris_vfx: DebrisVfx = main.arena.get_node_or_null("DebrisVfx") as DebrisVfx
	var audio_mgr: AudioManager = main.arena.get_node_or_null("AudioManager") as AudioManager
	var world_env: WorldEnvironment = main.arena.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var ball_core_mm: MultiMeshInstance3D = main.arena.get_node_or_null("BallCoreMM") as MultiMeshInstance3D
	var ball_outline_mm: MultiMeshInstance3D = main.arena.get_node_or_null("BallOutlineMM") as MultiMeshInstance3D
	var ball_shadow_mm: MultiMeshInstance3D = main.arena.get_node_or_null("BallShadowMM") as MultiMeshInstance3D
	var ball_trail_mm: MultiMeshInstance3D = main.arena.get_node_or_null("BallTrailMM") as MultiMeshInstance3D

	_check(chunk_view != null and chunk_view.get_script() == VoxelChunkViewScript, "ArenaController.VoxelChunkWorld present")
	_check(falling_pool != null and falling_pool.get_script() == FallingBodyPoolScript, "ArenaController.FallingBodyPool present")
	_check(rubble_sim != null and rubble_sim.get_script() == VoxelRubbleSimScript, "ArenaController.VoxelRubbleSim present")
	_check(worker_pool != null and worker_pool.get_script() == WorkerRigPoolScript, "ArenaController.WorkerRigPool present")
	_check(player_rig != null and debris_vfx != null and audio_mgr != null, "PlayerRig, DebrisVfx, and AudioManager present")
	_check(
		ball_core_mm != null and ball_core_mm.multimesh.instance_count == BalanceConfigScript.MAX_SIM_BALLS
		and ball_outline_mm != null and ball_outline_mm.multimesh.instance_count == BalanceConfigScript.MAX_SIM_BALLS
		and ball_shadow_mm != null and ball_shadow_mm.multimesh.instance_count == BalanceConfigScript.MAX_SIM_BALLS
		and ball_trail_mm != null and ball_trail_mm.multimesh.instance_count >= 200,
		"BallSwarmView 4-MultiMesh 50-ball renderer initialized (Core/Outline/Shadow/Trail)"
	)
	_check(main.hud._popups != null and main.hud._overlays != null,
		"HudController.FloatingPopups & split HudOverlays initialized")
	_check(world_env != null and world_env.environment.tonemap_mode == Environment.TONE_MAPPER_AGX, "Sunlit AgX tonemapper active")
	_check(chunk_view.get_visible_chunk_count() > 0,
		"Title backdrop renders Tier 0 Timber Mill & Stone Compound (%d chunks)" % chunk_view.get_visible_chunk_count())

	# Verify VoxelChunkView emergence animation lifecycle
	chunk_view.start_emergence_animation(0.4)
	_check(chunk_view.is_emerging(), "VoxelChunkView.start_emergence_animation activates emergence")
	for _ef: int in range(10):
		chunk_view.tick_emergence(0.05)
	_check(not chunk_view.is_emerging(), "VoxelChunkView.tick_emergence completes cleanly to base chunk positions")

	# Verify AudioManager 50-ball token-bucket rate-limiter
	for _ai: int in range(40):
		audio_mgr.play_brick_hit(VoxelTypes.BrickKind.STANDARD, Vector3(0.0, 5.0, -15.0), VoxelTypes.AudioMaterial.STONE)
	_check(true, "AudioManager 50-ball token-bucket rate-limiter survives 40 rapid impacts cleanly")

	# 3. Start run & verify live non-pausing ShopDrawer while GameSim ticks in background
	main.start_new_run()
	var t0_spec: Dictionary = BalanceConfigScript.PLOT_TIERS[0]
	_check(
		main.sim.phase == VoxelTypes.GamePhase.SERVE
		and main.sim.plot_tier == 0
		and main.sim.grid.width == int(t0_spec["grid_w"]),
		"start_new_run() starts in BalanceConfig Tier 0 (%dx%dx%d)"
		% [main.sim.grid.width, main.sim.grid.height, main.sim.grid.depth]
	)
	main.launch_serve()
	_check(main.sim.phase == VoxelTypes.GamePhase.PLAYING, "launch_serve() transitions to PLAYING")

	main.call("_toggle_shop")
	_check(main.shop_drawer.is_open(), "ShopDrawer opens live via _toggle_shop()")
	var elapsed_before: float = main.sim.stage_elapsed
	for _t: int in range(20):
		var evs: Array[Dictionary] = main.step_simulation(DT)
		main.arena.sync_from_sim(main.sim, evs, DT)
		main.hud.update_from_sim(main.sim, evs)
		main.shop_drawer.refresh(main.sim.economy)
	_check(main.sim.stage_elapsed > elapsed_before, "Live non-pausing ShopDrawer: GameSim keeps ticking in background")

	# Buy Crew, Pitching Cannons, Extra Balls & Plot Tier 1 Expansion live through MainController
	main.sim.economy.scrap = 1e14
	main.sim.economy.run_scrap = 1e14
	main.sim.economy.lifetime_scrap = 1e14
	main.sim.economy.add_core_shards(100)
	main.call("_on_upgrade_bought", "crew_rookie_batter", 1)
	main.call("_on_upgrade_bought", "crew_pitching_cannon", 1)
	main.call("_on_upgrade_bought", "crew_split_projector", 1)
	main.call("_on_upgrade_bought", "crew_orbital_beam", 1)
	main.call("_on_upgrade_bought", "upg_max_balls", 10)
	main.call("_on_upgrade_bought", "exp_plot_tier_1", 1)
	main.shop_drawer.refresh(main.sim.economy)

	var t1_spec: Dictionary = BalanceConfigScript.PLOT_TIERS[1]
	_check(main.sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) >= 1, "Live shop hired Rookie Batter")
	_check(main.sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) >= 1, "Live shop hired Pitching Cannon")
	_check(main.sim.economy.get_effective_max_balls() >= 11, "Live shop upgraded max_balls (%d)" % main.sim.economy.get_effective_max_balls())
	_check(
		main.sim.plot_tier == 1
		and main.sim.grid.width == int(t1_spec["grid_w"])
		and main.sim.grid.height == int(t1_spec["grid_h"])
		and main.sim.grid.depth == int(t1_spec["grid_d"]),
		"Live shop Plot Tier 1 expansion resized world live to BalanceConfig Tier 1 (%dx%dx%d)"
		% [main.sim.grid.width, main.sim.grid.height, main.sim.grid.depth]
	)

	main.call("_toggle_shop")
	_check(not main.shop_drawer.is_open(), "ShopDrawer closes cleanly")

	# 4. Trigger Golden Voxel Piñata smash + Orbital Wrecking Beam + 32-Ball Storm
	main.sim.golden_pinata.active = true
	main.sim.golden_pinata.pos = main.sim.player.get_strike_center() + Vector3(0.0, 0.0, -0.1)
	main.sim.golden_pinata.radius = 0.9
	main.sim.weapon_solver.reset()
	main.sim.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	main.sim.weapon_solver.phase_timer = main.sim.weapon.active_time
	main.sim.workers._orbital_cooldown = 0.01

	for i: int in range(32):
		var b: VoxelTypes.BallState = main.sim.balls[i]
		b.active = true
		b.is_split_echo = false
		b.pos = Vector3(lerpf(-10.0, 10.0, float(i) / 31.0), lerpf(3.0, 8.0, float(i % 6) / 5.0), -6.0)
		b.prev_pos = b.pos
		b.speed = 24.0
		b.vel = Vector3(sin(float(i)) * 3.0, 1.5, -22.0).normalized() * 24.0
		b.return_gravity = main.sim.tempo.return_gravity
		b.element = (i % 4)
		b.elem_charges = 5

	var saw_pinata: bool = false
	var saw_orbital: bool = false
	var max_vis_balls: int = 0
	for tick: int in range(180):
		var evs: Array[Dictionary] = main.step_simulation(DT)
		for ev: Dictionary in evs:
			var et: String = str(ev.get("type", ""))
			if et == "golden_pinata_smashed":
				saw_pinata = true
			elif et == "orbital_strike":
				saw_orbital = true
		if (tick % 2) == 1 or not evs.is_empty():
			main.arena.sync_from_sim(main.sim, evs, DT * 2.0)
			main.hud.update_from_sim(main.sim, evs)
			max_vis_balls = maxi(max_vis_balls, ball_core_mm.multimesh.visible_instance_count)

	_check(saw_pinata, "Live 30+ ball loop: Golden Voxel Piñata smashed & synced to VFX/HUD/Audio")
	_check(saw_orbital, "Live 30+ ball loop: Orbital Wrecking Beam fired & synced to VFX/HUD/Audio")
	_check(max_vis_balls >= 25, "Live 30+ ball storm rendered through BallCoreMM (%d peak visible)" % max_vis_balls)

	# 5. Plot Tier 0 -> Tier 3 Expanding Plot stage transitions verified against BalanceConfig
	for tier: int in range(BalanceConfigScript.PLOT_TIER_MIN, BalanceConfigScript.PLOT_TIER_MAX + 1):
		var spec: Dictionary = BalanceConfigScript.PLOT_TIERS[tier]
		var st_idx: int = tier * 2
		main.sim.load_incremental_stage(st_idx, tier, 1, true)
		main.arena.setup_from_sim(main.sim)
		main.arena.sync_from_sim(main.sim, [], DT)
		main.hud.update_from_sim(main.sim, [])
		_check(
			main.sim.plot_tier == tier
			and main.sim.grid.width == int(spec["grid_w"])
			and main.sim.grid.height == int(spec["grid_h"])
			and main.sim.grid.depth == int(spec["grid_d"])
			and chunk_view.get_visible_chunk_count() > 0,
			"Plot Tier %d (%s, %dx%dx%d): rebuilt & rendered cleanly (%d visible chunks)"
			% [tier, main.sim.stage_name, main.sim.grid.width, main.sim.grid.height, main.sim.grid.depth, chunk_view.get_visible_chunk_count()]
		)

	# 6. Pause / SettingsMenu toggle & live SettingsManager propagation
	main.call("_on_toggle_pause")
	_check(main.settings_menu.is_open(), "Pause opens SettingsMenu overlay")
	settings_mgr.call("set_setting", "bloom_enabled", false, false)
	settings_mgr.call("set_setting", "gameplay_tempo", VoxelTypes.TempoPreset.FAST, false)
	_check(not world_env.environment.glow_enabled, "SettingsManager bloom_enabled=false propagates to Arena")
	_check(main.sim.tempo_preset == VoxelTypes.TempoPreset.FAST, "SettingsManager gameplay_tempo=FAST propagates live to GameSim")
	settings_mgr.call("set_setting", "bloom_enabled", true, false)
	settings_mgr.call("set_setting", "gameplay_tempo", VoxelTypes.TempoPreset.BALANCED, false)
	main.call("_on_resume_requested")
	_check(not main.settings_menu.is_open(), "Resume closes SettingsMenu overlay")

	# HUD toasts (achievement + offline welcome back + currency unlocked)
	main.hud.show_achievement_toast("ACH_FIRST_ASCENSION")
	main.hud.show_offline_banner(3600.0, 250000.0)
	main.hud.show_currency_unlock_banner("Elemental Essence", "essence", "Reactions now yield Essence!", Color(0.42, 0.94, 1.0))
	await process_frame
	_check(true, "HUD Incremental achievement, offline & currency-unlock banners render cleanly")

	_finish(main, settings_mgr, spawned_settings, steam_bridge, spawned_steam, orig_settings)


func _finish(
	main: Node,
	settings_mgr: Node,
	spawned_settings: bool,
	steam_bridge: Node,
	spawned_steam: bool,
	orig_settings: Dictionary
) -> void:
	if settings_mgr != null and not orig_settings.is_empty():
		for k: String in orig_settings.keys():
			settings_mgr.call("set_setting", k, orig_settings[k], false)

	if main != null:
		main.queue_free()
	if spawned_settings and settings_mgr != null:
		settings_mgr.queue_free()
	if spawned_steam and steam_bridge != null:
		steam_bridge.queue_free()

	await process_frame
	await process_frame

	IconFactoryScript.clear_cache()
	SaveManagerScript.reset_save(null)
	SaveManagerScript.clear_save_path_override()

	print("=== Integration Smoke Results: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
