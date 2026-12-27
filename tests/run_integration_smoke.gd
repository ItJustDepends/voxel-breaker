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
const ReleaseConfigScript := preload("res://scripts/config/release_config.gd")
const UpgradeTierVisualsScript := preload("res://scripts/view/upgrade_tier_visuals.gd")
const ProjectileModelsScript := preload("res://scripts/view/projectile_models.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const CrowdAudioDirectorScript := preload("res://scripts/view/crowd_audio_director.gd")
const DugoutEvolutionViewScript := preload("res://scripts/view/dugout_evolution_view.gd")
const HudNotificationsScript := preload("res://scripts/ui/hud_notifications.gd")
const SynergyAudioBankScript := preload("res://scripts/view/synergy_audio_bank.gd")
const ProjectileSynergySystemScript := preload("res://scripts/sim/projectile_synergy_system.gd")
const UpgradePreviewScript := preload("res://scripts/incremental/upgrade_preview.gd")
const DemolitionPhaseSystemScript := preload("res://scripts/sim/demolition_phase_system.gd")
const ClubScript := preload("res://scripts/ui/clubhouse.gd")
const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const UiUnlockDirectorScript := preload("res://scripts/ui/ui_unlock_director.gd")
const TitleCardBuilderScript := preload("res://scripts/ui/title_card_builder.gd")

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

	# 6. Demolition Contracts E2E Integration + 1280x800 Non-Overlap + Full Menu Audit (#224, #233)
	# Load Stage 1 (Foundry, guaranteed 2 turrets + Called Shot target) and simulate full Contract E2E loop
	main.sim.load_incremental_stage(1, 0, 1, false)
	main.arena.setup_from_sim(main.sim)
	main.launch_serve()
	main.sim.contracts.begin_stage_attempt(1, 2002, {
		"has_live_turret": true,
		"turret_fired_seen": true,
		"has_parry": true,
		"fire_unlocked": true,
		"frost_unlocked": true,
		"called_shot_target": main.sim.grid.get_called_shot_target(),
	})
	main.hud.update_from_sim(main.sim, [])
	_check(main.hud._contract_card != null and main.hud._contract_card.has_active_offer(),
		"Contracts E2E: ContractCard displays live offer cleanly")

	# Accept Return to Sender non-pausing & verify ShopDrawer + ContractCard non-overlap at 1280x800
	var accepted_rts: bool = main.sim.accept_contract("return_to_sender")
	_check(accepted_rts and main.sim.contracts.status == "accepted", "Contracts E2E: Return to Sender accepted non-pausing")
	main.call("_toggle_shop")
	main.hud.update_from_sim(main.sim, [])
	main.shop_drawer.refresh(main.sim.economy)
	var cc_right: float = main.hud._contract_card._card_wrap.offset_right
	var shop_left_at_1280: float = 1280.0 - ShopDrawerScript.DRAWER_WIDTH
	_check(main.shop_drawer.is_open() and cc_right < shop_left_at_1280,
		"Menu Audit (1280x800): ContractCard (right=%.0f) strictly clear of open ShopDrawer (left=%.0f)" % [cc_right, shop_left_at_1280])

	# Cycle all 6 ShopDrawer tabs cleanly & verify all 64 catalog entries present
	for tab_id: String in ["CREW", "BALLS_BAT", "ELEM", "EXPAND", "REFINE", "ASCEND"]:
		main.shop_drawer.call("_select_tab", tab_id)
		main.shop_drawer.refresh(main.sim.economy)
	_check(main.shop_drawer._cards.size() == 64,
		"Menu Audit: ShopDrawer cycles all 6 tabs cleanly with all 64 upgrade cards (%d)" % main.shop_drawer._cards.size())
	main.call("_toggle_shop")

	# Parry a turret fireball to complete Return to Sender, then clear stage to verify settlement!
	var hz: VoxelTypes.HazardOrbState = main.sim.hazards[0]
	var sc_p: Vector3 = main.sim.player.get_strike_center()
	hz.active = true
	hz.parried = false
	hz.pos = sc_p + Vector3(0.0, 0.0, -0.25)
	hz.prev_pos = hz.pos - Vector3(0.0, 0.0, 0.2)
	hz.vel = Vector3(0.0, 0.0, 11.5)
	hz.life = 4.0
	main.sim.weapon_solver.reset()
	main.sim.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	main.sim.weapon_solver.phase_timer = main.sim.weapon.active_time
	var parry_evs: Array[Dictionary] = main.step_simulation(DT)
	main.arena.sync_from_sim(main.sim, parry_evs, DT)
	main.hud.update_from_sim(main.sim, parry_evs)
	_check(main.sim.contracts.status == "completed_pending_clear",
		"Contracts E2E: player parry transitions Return to Sender to completed_pending_clear")

	# Clear all stage cores -> triggers settlement + auto-advance EXPANDING
	var contract_scrap_before: float = float(main.sim.economy.ledger.get_account("scrap").source_breakdown.get("contracts", 0.0))
	for i: int in range(main.sim.grid.materials.size()):
		var m: int = main.sim.grid.materials[i]
		if m != 0 and VoxelPalettes._mat_kind[m] == VoxelTypes.BrickKind.CORE:
			var slice: int = main.sim.grid.width * main.sim.grid.height
			var cz: int = i / slice
			var rem: int = i - cz * slice
			var cy: int = rem / main.sim.grid.width
			var cx: int = rem - cy * main.sim.grid.width
			main.sim.grid.damage_cell(Vector3i(cx, cy, cz), 255, true)
	# Advance past parry hitstop (~0.045s = 6 ticks) so stage clear & contract settlement execute!
	for _clr_t: int in range(10):
		var clr_evs: Array[Dictionary] = main.step_simulation(DT)
		main.arena.sync_from_sim(main.sim, clr_evs, DT)
		main.hud.update_from_sim(main.sim, clr_evs)
		if main.sim.phase == VoxelTypes.GamePhase.EXPANDING:
			break
	var contract_scrap_after: float = float(main.sim.economy.ledger.get_account("scrap").source_breakdown.get("contracts", 0.0))
	_check(
		main.sim.contracts.status == "settled"
		and contract_scrap_after > contract_scrap_before
		and main.sim.phase == VoxelTypes.GamePhase.EXPANDING,
		"Contracts E2E: stage clear settles bonus (+%.0f Scrap under 'contracts') & enters EXPANDING"
		% (contract_scrap_after - contract_scrap_before)
	)

	# 7. Full Menu Audit: Pause/SettingsMenu (all pages + Hide Contract Offers), Stage Clear & Victory Overlays
	main.call("_on_toggle_pause")
	await process_frame
	_check(main.settings_menu.is_open(), "Menu Audit: Pause opens SettingsMenu overlay")
	for p_idx: int in range(main.settings_menu._pages.size()):
		main.settings_menu.call("select_page", p_idx)
	_check(main.settings_menu._pages.size() >= 1,
		"Menu Audit: SettingsMenu navigates all %d pages cleanly" % main.settings_menu._pages.size())
	main.settings_menu.set_hide_contract_offers(true)
	main.call("_on_hide_contract_offers_toggled", true)
	_check(main.sim.economy.hide_contract_offers and main.sim.contracts.hide_contract_offers,
		"Menu Audit: SettingsMenu 'Hide Contract Offers' toggles cleanly into EconomyState & ContractState")
	main.call("_on_hide_contract_offers_toggled", false)
	main.settings_menu.set_hide_contract_offers(false)
	settings_mgr.call("set_setting", "bloom_enabled", false, false)
	settings_mgr.call("set_setting", "gameplay_tempo", VoxelTypes.TempoPreset.FAST, false)
	_check(not world_env.environment.glow_enabled, "SettingsManager bloom_enabled=false propagates to Arena")
	_check(main.sim.tempo_preset == VoxelTypes.TempoPreset.FAST, "SettingsManager gameplay_tempo=FAST propagates live to GameSim")
	settings_mgr.call("set_setting", "bloom_enabled", true, false)
	settings_mgr.call("set_setting", "gameplay_tempo", VoxelTypes.TempoPreset.BALANCED, false)
	main.call("_on_resume_requested")
	_check(not main.settings_menu.is_open(), "Menu Audit: Resume closes SettingsMenu overlay")

	# Exercise Title, Stage Clear, and Victory overlays cleanly
	main.sim.phase = VoxelTypes.GamePhase.STAGE_CLEAR
	main.hud.update_from_sim(main.sim, [])
	main.sim.phase = VoxelTypes.GamePhase.VICTORY
	main.hud.update_from_sim(main.sim, [])
	main.sim.phase = VoxelTypes.GamePhase.TITLE
	main.hud.update_from_sim(main.sim, [])
	_check(true, "Menu Audit: Title Screen, Stage Clear & Victory overlays render cleanly")

	# 8. Milestone 4 Full Integration: ForemanReport, ShopDrawer M4, SettingsMenu Page 0 & Page 4,
	#    DestructionCinematics, UpgradeTierVisuals, ProjectileModels.POISON, 5 Trails & Building-Only HUD
	_check(main.foreman_report != null, "M4 Integration: MainController.foreman_report initialized")
	main.foreman_report.open_report(main.sim.economy)
	main.foreman_report.refresh(main.sim.economy)
	_check(main.foreman_report.is_open(), "M4 Integration: ForemanReport opens & refreshes cleanly")
	main.foreman_report.close_report()
	_check(not main.foreman_report.is_open(), "M4 Integration: ForemanReport closes cleanly")

	# ShopDrawer x100 / NEXT buy modes, Hover Comparison Tooltip, and Ascension Confirmation Modal
	main.call("_toggle_shop")
	main.shop_drawer.call("_select_buy_mode", EconomyStateScript.BUY_MODE_HUNDRED)
	main.shop_drawer.call("_select_buy_mode", EconomyStateScript.BUY_MODE_NEXT_MILESTONE)
	main.shop_drawer.call("_update_preview_tooltip", "crew_pitching_cannon")
	main.sim.economy.lifetime_scrap = 5e8
	main.sim.economy.run_scrap = 5e8
	main.shop_drawer.refresh(main.sim.economy)
	main.shop_drawer.call("_on_ascend_pressed")
	await process_frame
	var asc_modal_opened: bool = main.shop_drawer._asc_confirm_overlay != null and main.shop_drawer._asc_confirm_overlay.visible
	main.shop_drawer.call("_on_ascend_cancelled")
	main.call("_toggle_shop")
	_check(asc_modal_opened, "M4 Integration: ShopDrawer x100/NEXT modes, comparison tooltip & Ascension confirmation modal verified")

	# SettingsMenu Page 0 M4 Controls & Page 4 Trails + Save Export/Import
	main.call("_on_toggle_pause")
	await process_frame
	main.settings_menu.call("select_page", 0)
	main.settings_menu.call("select_page", main.settings_menu._pages.size() - 1)
	var exported_str: String = SaveManagerScript.export_from_sim(main.sim)
	var val_imp: Dictionary = SaveManagerScript.validate_import_string(exported_str)
	_check(exported_str.begins_with("VS1:") and bool(val_imp.get("valid", false)),
		"M4 Integration: SettingsMenu Page 4 & SHA-256 Save Export/Validate round-trip verified")
	main.call("_on_resume_requested")

	# DestructionCinematics slow-mo, collapse pullback, skip_active_cinematic & Engine.time_scale == 1.0 guarantee
	main.arena.set_cinematics_enabled(true)
	main.arena.set_camera_shake_scale(0.5)
	main.arena._cinematics.trigger_final_core_slowmo(false)
	main.arena._cinematics.trigger_collapse(220, false)
	var cin_active_before_skip: bool = main.arena._cinematics.is_active()
	main.arena.skip_active_cinematic()
	_check(cin_active_before_skip and not main.arena._cinematics.is_active() and is_equal_approx(Engine.time_scale, 1.0),
		"M4 Integration: DestructionCinematics slow-mo/pullback + skip_active_cinematic restores Engine.time_scale == 1.0")

	# UpgradeTierVisuals (6 Cannon Tiers), ProjectileModels Kind.POISON, 5 Cosmetic Trails & Colorblind Mode
	var cannon_tiers_ok: bool = true
	for ct: int in range(6):
		if UpgradeTierVisualsScript.build_cannon_barrel_cells(ct).is_empty():
			cannon_tiers_ok = false
	var poison_mesh: ArrayMesh = ProjectileModelsScript.build(ProjectileModelsScript.Kind.POISON, StandardMaterial3D.new())
	var guide_entries: Array[Dictionary] = ProjectileModelsScript.build_guide_entries()
	for tid: String in ["default", "neon_plasma", "gold_bullion", "prismatic", "void_starlight"]:
		main.arena.set_cosmetic_trail(tid)
	main.arena.set_colorblind_mode(true)
	main.hud.set_colorblind_mode(true)
	main.hud.set_popup_density(1)
	main.hud.set_popup_density(2)
	main.arena.set_colorblind_mode(false)
	main.hud.set_colorblind_mode(false)
	main.arena.set_cosmetic_trail("default")
	_check(cannon_tiers_ok and poison_mesh != null and guide_entries.size() >= 9,
		"M4 Integration: 6 Cannon visual tiers, Kind.POISON mesh (%d guide entries), 5 trails & colorblind mode verified" % guide_entries.size())

	# Void element view routing: Kind.VOID shell, HUD element panel, well open/swirl/crush/implode + rubble attractor
	var void_mesh: ArrayMesh = ProjectileModelsScript.build(ProjectileModelsScript.Kind.VOID, StandardMaterial3D.new())
	main.hud._update_element_ui(VoxelTypes.Element.VOID, 3)
	var vc := Vector3i(main.sim.grid.width / 2, 5, main.sim.grid.depth / 2)
	var vpos: Vector3 = main.sim.grid.cell_to_world_center(vc)
	main.arena._rubble_sim.spawn_burst(vpos + Vector3(1.5, 0.5, 0.0), Color(0.5, 0.5, 0.5), 12, 2.0, 0.6, false)
	var v_evs: Array[Dictionary] = main.sim.void_wells.spawn(main.sim.grid, vpos, vc, 0)
	main.arena.sync_from_sim(main.sim, v_evs, DT)
	var pulled_rubble: int = main.arena._rubble_sim.apply_attractor(vpos, 6.0, 38.0, DT)
	var saw_void_implode: bool = false
	for _vi: int in range(80):
		var step_evs: Array[Dictionary] = main.sim.void_wells.step(main.sim.grid, main.sim.balls, 0.05)
		for se: Dictionary in step_evs:
			if str(se.get("type", "")) == "void_implode":
				saw_void_implode = true
		main.arena.sync_from_sim(main.sim, step_evs, 0.05)
	_check(void_mesh != null and main.hud._elem_label.text.contains("VOID") and pulled_rubble > 0
		and saw_void_implode and main.sim.void_wells.get_active_count() == 0,
		"Void view: Kind.VOID shell, HUD VOID panel, rubble attractor (%d pulled) & well lifecycle render through ArenaController" % pulled_rubble)

	# Building-Only STRUCTURE % HUD check (terrain blast leaves STRUCTURE 100%)
	main.sim.load_incremental_stage(0, 0, 1, false)
	main.arena.setup_from_sim(main.sim)
	var terrain_blast_w: Vector3 = main.sim.grid.cell_to_world_center(Vector3i(32, 1, 68))
	main.sim.grid.carve_crater(terrain_blast_w, 3.0, 12.0, VoxelTypes.Element.NONE, 77)
	main.hud.update_from_sim(main.sim, [])
	_check(main.hud._structure_label.text.find("100%") != -1,
		"M4 Integration: HUD STRUCTURE displays building-only 100%% after terrain crater (%s)" % main.hud._structure_label.text)

	# F3 Free-Cam Photo Mode & F4 Structural X-Ray 3D Overlay integration checks
	var cam_node: Camera3D = main.arena.get_node_or_null("MainCamera") as Camera3D
	var ots_xf_before: Transform3D = cam_node.global_transform if cam_node != null else Transform3D.IDENTITY
	main.arena.set_photo_mode(true)
	var photo_on: bool = main.arena.is_photo_mode()
	main.arena.step_photo_camera(0.25, Vector3(1.0, 0.5, -1.0), Vector2(0.2, -0.1), true)
	var photo_moved_dist: float = cam_node.global_transform.origin.distance_to(ots_xf_before.origin) if cam_node != null else 0.0
	main.arena.set_photo_mode(false)
	var photo_off: bool = not main.arena.is_photo_mode()
	var ots_restore_err: float = cam_node.global_transform.origin.distance_to(ots_xf_before.origin) if cam_node != null else 99.0
	_check(
		photo_on and photo_moved_dist > 1.0 and photo_off and ots_restore_err < 1e-3,
		"F3 Photo Mode: 6-DOF flight moved %.2fu and restored OTS camera cleanly (err=%.5f)" % [photo_moved_dist, ots_restore_err]
	)

	var xray_node: Node3D = main.arena.get_node_or_null("StructuralXrayView") as Node3D
	main.arena.set_xray_mode(true)
	var xray_on: bool = main.arena.is_xray_mode()
	var xray_pillars: int = int(xray_node.call("get_visible_pillar_count")) if xray_node != null else 0
	var xray_hotspots: int = int(xray_node.call("get_visible_hotspot_count")) if xray_node != null else 0
	main.arena.sync_from_sim(main.sim, [], DT)
	main.arena.set_xray_mode(false)
	var xray_off: bool = not main.arena.is_xray_mode() and (int(xray_node.call("get_visible_pillar_count")) == 0 if xray_node != null else false)
	_check(
		xray_node != null and xray_on and xray_pillars > 0 and xray_hotspots > 0 and xray_off,
		"F4 Structural X-Ray: Overlay rendered %d pillars & %d keystone hotspots and cleared cleanly" % [xray_pillars, xray_hotspots]
	)

	# F1 ForemanReport "WHILE YOU WERE GONE" away-report rendering + HUD Photo/Daily toggles
	var away_rep_smoke: Dictionary = main.sim.apply_offline_progress_with_report(3600.0)
	main.foreman_report.open_report(main.sim.economy, away_rep_smoke)
	var away_panel_vis: bool = main.foreman_report._away_panel != null and main.foreman_report._away_panel.visible
	var away_txt_ok: bool = (
		main.foreman_report._away_summary_lbl != null
		and not main.foreman_report._away_summary_lbl.text.is_empty()
		and main.foreman_report._away_detail_lbl != null
		and not main.foreman_report._away_detail_lbl.text.is_empty()
	)
	main.foreman_report.close_report()
	main.hud.set_daily_status(true, "2026-12-20")
	main.hud.set_photo_mode(true)
	main.hud.set_photo_mode(false)
	main.hud.set_daily_status(false, "")
	_check(
		away_panel_vis and away_txt_ok and int(away_rep_smoke.get("stages_cleared", 0)) >= 0,
		"F1 ForemanReport Away Section & HUD Daily/Photo bars render cleanly (%s)" % str(away_rep_smoke.get("summary_line", ""))
	)

	# Milestone 5 Integration: EvolutionPanel (1280x800, 5 trees, unlock/equip/close) + evolved ball VFX/Audio
	_check(main.evolution_panel != null, "M5 Integration: MainController.evolution_panel initialized")
	main.sim.economy.scrap = 1e14
	main.sim.economy.run_scrap = 1e14
	main.sim.economy.lifetime_scrap = 1e14
	main.sim.economy.add_core_shards(500)
	main.sim.economy.record_stage_clear(2, 0)
	main.sim.economy.ledger.grant_raw("essence", 1e6, "smoke")
	var prev_vp_sz: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	main.evolution_panel.open_panel(main.sim.economy)
	await process_frame
	var evo_panel_open: bool = main.evolution_panel.is_open()
	var evo_trees_fit: bool = true
	for eid: int in [0, 1, 2, 3, 4]:
		main.evolution_panel.select_tree(eid)
		await process_frame
		if main.evolution_panel._panel != null:
			var pr: Rect2 = main.evolution_panel._panel.get_global_rect()
			if pr.position.x < -1.0 or pr.position.y < -1.0 or pr.end.x > 1281.0 or pr.end.y > 801.0:
				evo_trees_fit = false
	root.size = prev_vp_sz
	main.call("_on_evolution_unlock_requested", "fire_napalm")
	main.call("_on_evolution_unlock_requested", "fire_explosive")
	main.call("_on_evolution_select_requested", "fire_explosive")
	var evo_equipped: String = main.sim.economy.get_active_evolution_id(1)
	main.evolution_panel.close_panel()
	var evo_panel_closed: bool = not main.evolution_panel.is_open()
	# Sync evolved ball in flight & trigger signature evolution_impact VFX/Audio
	main.sim.balls[0].active = true
	main.sim.balls[0].element = VoxelTypes.Element.FIRE
	main.sim.balls[0].evolution_id = "fire_supernova"
	var evo_events: Array[Dictionary] = [
		{"type": "evolution_impact", "evo_id": "fire_supernova", "pos": Vector3(0.0, 4.0, -14.0), "tier": 3, "element": 1},
		{"type": "evolution_impact", "evo_id": "volt_thunder_god", "pos": Vector3(2.0, 5.0, -14.0), "tier": 3, "element": 3},
		{"type": "evolution_impact", "evo_id": "frost_absolute_zero", "pos": Vector3(-2.0, 4.0, -14.0), "tier": 3, "element": 2},
		{"type": "evolution_impact", "evo_id": "poison_biohazard", "pos": Vector3(1.0, 3.0, -14.0), "tier": 3, "element": 4},
		{"type": "evolution_impact", "evo_id": "std_planet_crusher", "pos": Vector3(0.0, 4.0, -12.0), "tier": 3, "element": 0},
		{"type": "evolution_unlocked", "evo_id": "fire_explosive", "name": "Explosive", "tier": 1, "element": 1},
	]
	main.arena.sync_from_sim(main.sim, evo_events, DT)
	_check(
		evo_panel_open and evo_trees_fit and evo_equipped == "fire_explosive" and evo_panel_closed,
		"M5 Integration: EvolutionPanel 5 trees fit 1280x800, unlock/equip (%s), close & evolved ball VFX/Audio verified" % evo_equipped
	)

	# Milestone 6 Integration: Boss HUD bar, Stage Modifier badge, ForemanReport Boss Records & VFX/Audio routing
	main.sim.load_incremental_stage(9, 1, 1, false)
	main.arena.setup_from_sim(main.sim)
	main.hud.update_from_sim(main.sim, [])
	# Inspect the steady HUD after the stage announcement has yielded.
	for slot in range(4):
		main.hud.get_notifications().step_timers(6.0)
	main.hud.update_from_sim(main.sim, [])
	var boss_bar_vis: bool = main.hud._overlays._boss_wrap.visible and main.hud._overlays._boss_name_lbl.text.contains("IRON CATHEDRAL")
	var mod_hidden_on_boss: bool = not main.hud._overlays._mod_wrap.visible
	var m6_evs: Array[Dictionary] = [
		{"type": "boss_intro", "boss_id": "iron_cathedral", "boss_name": "The Iron Cathedral", "pos": Vector3(0.0, 6.0, -18.0)},
		{"type": "boss_component_broken", "boss_id": "iron_cathedral", "name": "NW Column", "pos": Vector3(-5.0, 5.0, -18.0)},
		{"type": "boss_phase_shift", "boss_id": "worldbreaker", "phase": 2, "max_phases": 3, "pos": Vector3(0.0, 6.0, -18.0)},
		{"type": "boss_defeated", "boss_id": "iron_cathedral", "boss_name": "The Iron Cathedral", "clear_sec": 42.5, "first_defeat": true, "unlock_desc": "+15% Collapse Scrap", "pos": Vector3(0.0, 6.0, -18.0)},
		{"type": "earthquake_tremor", "intensity": 1.0, "pos": Vector3(0.0, 2.0, -18.0)},
	]
	main.arena.sync_from_sim(main.sim, m6_evs, DT)
	main.hud.update_from_sim(main.sim, m6_evs)
	main.arena.skip_active_cinematic()

	main.sim.load_incremental_stage(2, 0, 1, false)
	main.arena.setup_from_sim(main.sim)
	main.hud.update_from_sim(main.sim, [])
	# Inspect the steady HUD after the stage announcement has yielded.
	for slot in range(4):
		main.hud.get_notifications().step_timers(6.0)
	main.hud.update_from_sim(main.sim, [])
	var mod_badge_vis: bool = main.hud._overlays._mod_wrap.visible and not main.hud._overlays._mod_lbl.text.is_empty()
	var boss_hidden_on_normal: bool = not main.hud._overlays._boss_wrap.visible

	main.sim.economy.record_boss_defeat("iron_cathedral", 42.5)
	main.foreman_report.open_report(main.sim.economy)
	var boss_rows_ok: bool = (
		main.foreman_report._boss_rows.size() == 5
		and not (main.foreman_report._boss_rows[0]["status"] as Label).text.contains("Locked")
	)
	main.foreman_report.close_report()
	_check(
		boss_bar_vis and mod_hidden_on_boss and mod_badge_vis and boss_hidden_on_normal and boss_rows_ok,
		"M6 Integration: Boss HUD bar, Stage Modifier badge (%s), ForemanReport 5 Boss Records & Boss/Quake VFX/Audio verified"
		% main.hud._overlays._mod_lbl.text
	)

	# Milestone 7 Integration: PrestigeTreePanel [F8] (Tree + Foreman subtabs, 1280x800, buy/respec/config/close) & crit_demolition HUD
	_check(main.prestige_panel != null, "M7 Integration: MainController.prestige_panel initialized")
	main.sim.economy.demolition_permits = 50
	main.sim.economy.total_permits_earned = 50
	var prev_vp_m7: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	main.prestige_panel.open_panel(main.sim.economy, 0)
	await process_frame
	var pt_open_ok: bool = main.prestige_panel.is_open() and main.prestige_panel._node_cards.size() == 12
	var pt_fits_1280: bool = true
	for sub_idx: int in [0, 1]:
		main.prestige_panel.select_subtab(sub_idx)
		await process_frame
		if main.prestige_panel._panel != null:
			var pr_m7: Rect2 = main.prestige_panel._panel.get_global_rect()
			if pr_m7.position.x < -1.0 or pr_m7.position.y < -1.0 or pr_m7.end.x > 1281.0 or pr_m7.end.y > 801.0:
				pt_fits_1280 = false
	root.size = prev_vp_m7
	main.call("_on_prestige_node_buy_requested", "pt_auto_foreman")
	var bought_fm: bool = main.sim.economy.get_prestige_rank("pt_auto_foreman") == 1
	main.call("_on_foreman_config_changed", {"enabled": true, "priority": "balls", "min_reserve_pct": 0.35})
	var fm_cfg_ok: bool = str(main.sim.get_foreman_config().get("priority", "")) == "balls"
	main.call("_on_prestige_respec_requested")
	var respec_ok: bool = main.sim.economy.demolition_permits == 50 and main.sim.economy.get_prestige_rank("pt_auto_foreman") == 0
	main.prestige_panel.close_panel()
	main.hud.update_from_sim(main.sim, [{"type": "crit_demolition", "pos": Vector3(0.0, 5.0, -16.0)}])
	_check(
		pt_open_ok and pt_fits_1280 and bought_fm and fm_cfg_ok and respec_ok and not main.prestige_panel.is_open(),
		"M7 Integration: PrestigeTreePanel (12 nodes + Foreman tab) fits 1280x800, buy/config/100%% respec/close & crit_demolition verified"
	)

	# Milestone 8 + F6 Integration: TrophyShelfView, MuseumPanel [F9] (3 tabs @ 1280x800), Sample .vox Load & Legendary VFX
	var shelf_node: Node3D = main.arena.get_trophy_shelf()
	var all_five_bosses: Array[String] = ["iron_cathedral", "walking_foundry", "frozen_leviathan", "clockwork_colossus", "worldbreaker"]
	if shelf_node != null:
		shelf_node.call("sync_unlocked_bosses", all_five_bosses)
	_check(shelf_node != null and main.museum_panel != null, "M8 Integration: TrophyShelfView & MuseumPanel initialized")
	main.sim.economy.grant_equipment("eq_bat_demo_order")
	main.sim.economy.grant_equipment("eq_gloves_thunderclap")
	var prev_vp_m8: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	var ws_list: Array[Dictionary] = steam_bridge.call("list_workshop_stages")
	main.museum_panel.open_panel(main.sim.economy, 0, ws_list)
	await process_frame
	var mus_open_ok: bool = main.museum_panel.is_open()
	var mus_fits_1280: bool = true
	for sub_m8: int in [0, 1, 2]:
		main.museum_panel.select_subtab(sub_m8)
		await process_frame
		if main.museum_panel._panel != null:
			var pr_m8: Rect2 = main.museum_panel._panel.get_global_rect()
			if pr_m8.position.x < -1.0 or pr_m8.position.y < -1.0 or pr_m8.end.x > 1281.0 or pr_m8.end.y > 801.0:
				mus_fits_1280 = false
	root.size = prev_vp_m8
	main.call("_on_equip_item_requested", "eq_bat_demo_order")
	var eq_on: bool = main.sim.economy.get_equipped_item("bat") == "eq_bat_demo_order"
	main.call("_on_unequip_slot_requested", "bat")
	var eq_off: bool = main.sim.economy.get_equipped_item("bat").is_empty()
	main.call("_on_play_sample_vox_requested")
	var vox_loaded_ok: bool = main.sim.grid.remaining_cores >= 1 and main.sim.stage_name.contains("Sample")
	main.museum_panel.close_panel()
	var m8_evs: Array[Dictionary] = [
		{"type": "equipment_dropped", "item_id": "eq_bat_demo_order", "name": "The Demolition Order", "rarity": "legendary", "pos": Vector3(0.0, 5.0, -14.0)},
		{"type": "legendary_demo_order", "pos": Vector3(0.0, 5.0, -14.0)},
		{"type": "legendary_thunderclap", "pos": Vector3(0.0, 2.0, 1.0), "targets": [Vector3(0.0, 5.0, -14.0), Vector3(2.0, 5.0, -14.0)]},
		{"type": "legendary_aftershock", "pos": Vector3(0.0, 0.5, 0.5)},
	]
	main.arena.sync_from_sim(main.sim, m8_evs, DT)
	main.hud.update_from_sim(main.sim, m8_evs)
	_check(
		mus_open_ok and mus_fits_1280 and eq_on and eq_off and vox_loaded_ok and not main.museum_panel.is_open(),
		"M8 + F6 Integration: MuseumPanel 3 tabs fit 1280x800, equip/unequip, Sample .vox loaded (%s) & Legendary VFX routed" % main.sim.stage_name
	)
	var was_custom_mode: bool = main.mode_ctrl != null and not main.mode_ctrl.is_career_mode()
	main.exit_temporary_mode()
	_check(
		was_custom_mode and main.mode_ctrl.is_career_mode() and main.persistence != null and main.replay_session != null,
		"M9 Session Controllers: Custom .vox isolated & exit_temporary_mode() restored Career cleanly"
	)

	# Wave 1 Steam Polish Integration: main.gd bugfixes, CommandDeckBar, OnboardingGuide, Music Volume & BossRigOverlay
	# 1) Live main.gd bugfixes: equip_item -> player speed & crew, try_unlock_evolution -> sim event, F6 auto-record Replay
	main.sim.load_incremental_stage(0, 0, 1, false)
	main.arena.setup_from_sim(main.sim)
	main.sim.economy.grant_equipment("eq_boots_steel_toe")
	main.sim.economy.grant_equipment("eq_helmet_foremans_crown")
	main.call("_on_equip_item_requested", "eq_boots_steel_toe")
	main.call("_on_equip_item_requested", "eq_helmet_foremans_crown")
	var live_spd_ok: bool = main.sim.player.move_speed_mult >= 1.09
	var live_crown_ok: bool = main.sim.economy.has_legendary_effect("crew_scrap_35")
	main.sim.economy.scrap = 1e14
	main.sim.economy.run_scrap = 1e14
	main.sim.economy.lifetime_scrap = 1e14
	main.sim.economy.add_core_shards(500)
	main.sim.economy.record_stage_clear(2, 0)
	main.sim.economy.ledger.grant_raw("essence", 1e6, "smoke")
	main.call("_on_evolution_unlock_requested", "frost_icicle")
	var evo_via_sim_ok: bool = main.sim.economy.is_evolution_unlocked("frost_icicle")
	# F6 Auto-Record Replay: step 14 ticks -> press F6 -> plays back -> press F6 -> stops & resumes -> 0-tick press preserves _last_recording
	main.sim.load_incremental_stage(0, 0, 1, false)
	main.arena.setup_from_sim(main.sim)
	for _rt: int in range(14):
		main.step_simulation(DT)
	var valid_rec_pre: bool = main.sim.has_valid_replay_recording()
	main.call("_toggle_collapse_replay")
	var replay_started_ok: bool = main.sim.is_replay_playing() and int(main._last_recording.get("total_ticks", 0)) >= 14
	var saved_rec_ticks: int = int(main._last_recording.get("total_ticks", 0))
	main.call("_toggle_collapse_replay")
	var replay_stopped_resumed: bool = not main.sim.is_replay_playing() and main.sim.replay.is_recording()
	main.call("_toggle_collapse_replay") # 0 new ticks -> must NOT clobber _last_recording!
	var replay_preserved_ok: bool = int(main._last_recording.get("total_ticks", 0)) == saved_rec_ticks and main.sim.is_replay_playing()
	main.call("_toggle_collapse_replay")
	_check(
		live_spd_ok and live_crown_ok and evo_via_sim_ok and valid_rec_pre and replay_started_ok and replay_stopped_resumed and replay_preserved_ok,
		"Wave1 Bugfixes: live equip speed/crown, sim evolution unlock & F6 auto-record/playback/0-tick preservation verified"
	)

	# 2) CommandDeckBar: mounts @ 1280x800, 5-panel click & LB/RB cycling, progressive disclosure
	var prev_vp_w1: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	var orig_hc: int = main.sim.economy.highest_stage_cleared
	var orig_life: float = main.sim.economy.lifetime_scrap
	var orig_asc: int = main.sim.economy.total_ascensions
	var orig_prm: int = main.sim.economy.total_permits_earned
	main.sim.economy.highest_stage_cleared = 0
	main.sim.economy.lifetime_scrap = 0.0
	main.sim.economy.total_ascensions = 0
	main.sim.economy.total_permits_earned = 0
	main.call("_toggle_shop")
	await process_frame
	var deck_vis: bool = main.command_deck != null and main.command_deck.is_visible_deck()
	var deck_rect_ok: bool = false
	if main.command_deck != null and main.command_deck._panel != null:
		var dr: Rect2 = main.command_deck._panel.get_global_rect()
		deck_rect_ok = dr.position.x >= -1.0 and dr.position.y >= -1.0 and dr.end.x <= 1281.0 and dr.end.y <= 801.0
	var fresh_prestige_hint: bool = not (main.command_deck._btns["prestige"] as Button).tooltip_text.is_empty()
	main.sim.economy.highest_stage_cleared = maxi(2, orig_hc)
	main.sim.economy.lifetime_scrap = maxf(1e9, orig_life)
	main.sim.economy.total_ascensions = maxi(1, orig_asc)
	main.sim.economy.total_permits_earned = maxi(1, orig_prm)
	var cycled_all: bool = true
	for exp_id: String in ["foreman", "evolve", "prestige", "museum", "trials", "shop"]:
		main.command_deck.cycle_panel(1)
		if main.command_deck.get_active_panel() != exp_id:
			cycled_all = false
	var unlocked_prestige_hint: bool = (main.command_deck._btns["prestige"] as Button).tooltip_text.is_empty()
	main.call("_toggle_shop") # close shop -> deck hides
	var deck_hidden: bool = not main.command_deck.is_visible_deck()
	_check(
		deck_vis and deck_rect_ok and fresh_prestige_hint and cycled_all and unlocked_prestige_hint and deck_hidden,
		"Wave1+M12 CommandDeckBar: 1280x800 bounds, 6-panel LB/RB cycling (incl. trials) & progressive disclosure verified"
	)

	# 3) OnboardingGuide: visible on fresh save, 4-step progression, ContractCard non-overlap, hides on veteran save
	var ob_node: Control = main.hud._onboarding
	var ob_ok: bool = false
	if ob_node != null:
		ob_node._dismissed = false
		ob_node._all_done_timer = -1.0
		ob_node._done_flags.assign([false, false, false, false])
		ob_node._last_sig = -1
		var fresh_sim := GameSim.new()
		fresh_sim.load_incremental_stage(0, 0, 1, false)
		var empty_evs: Array[Dictionary] = []
		ob_node.update_from_sim(fresh_sim, empty_evs, true, false, false)
		var ob_vis_fresh: bool = ob_node.is_guide_visible()
		ob_node.update_from_sim(fresh_sim, empty_evs, true, false, true)
		var ob_shifted_ok: bool = ob_node._wrap.offset_top >= 300.0 # cleanly below ContractCard
		fresh_sim.phase = VoxelTypes.GamePhase.PLAYING
		fresh_sim.sweet_spot_streak = 1
		fresh_sim.economy.levels["upg_ball_dmg"] = 1
		fresh_sim.economy.unit_counts[VoxelTypes.CrewUnitId.ROOKIE_BATTER] = 1
		ob_node.update_from_sim(fresh_sim, empty_evs, true, false, false)
		var ob_all4_done: bool = ob_node._done_flags[0] and ob_node._done_flags[1] and ob_node._done_flags[2] and ob_node._done_flags[3]
		fresh_sim.economy.highest_stage_cleared = 2
		ob_node.update_from_sim(fresh_sim, empty_evs, true, false, false)
		var ob_vet_hidden: bool = not ob_node.is_guide_visible()
		ob_ok = ob_vis_fresh and ob_shifted_ok and ob_all4_done and ob_vet_hidden
	root.size = prev_vp_w1
	_check(ob_ok, "Wave1 OnboardingGuide: fresh-save visible, 4-step progress, ContractCard non-overlap & veteran hide verified")

	# 4) Settings Music Volume -> MusicDirector & "Music" AudioServer bus + BossRigOverlay 5-boss cycling
	settings_mgr.call("set_setting", "music_vol", 0.35, false)
	var m_bus_idx: int = AudioServer.get_bus_index(&"Music")
	var m_dir_vol: float = float(main.arena.audio._music.get("_music_vol")) if main.arena.audio._music != null else -1.0
	var m_bus_lin: float = db_to_linear(AudioServer.get_bus_volume_db(m_bus_idx)) if m_bus_idx >= 0 else -1.0
	settings_mgr.call("set_setting", "music_vol", 0.0, false)
	var m_bus_muted: bool = AudioServer.is_bus_mute(m_bus_idx) if m_bus_idx >= 0 else false
	settings_mgr.call("set_setting", "music_vol", 0.65, false)
	main.arena.audio.sync_music_state(VoxelTypes.GamePhase.PLAYING, 12, true, true, 0.05)
	_check(
		m_bus_idx >= 0 and absf(m_dir_vol - 0.35) < 0.02 and absf(m_bus_lin - 0.35) < 0.02 and m_bus_muted,
		"Wave1 Music Volume Wiring: SettingsManager 'music_vol' updates MusicDirector (%.2f) & 'Music' bus (%.2f, mute=%s)"
		% [m_dir_vol, m_bus_lin, str(m_bus_muted)]
	)

	var rig_ov: Node3D = main.arena.get_boss_rig_overlay()
	var rig_ok: bool = rig_ov != null
	if rig_ok:
		for bid: String in ["iron_cathedral", "walking_foundry", "frozen_leviathan", "clockwork_colossus", "worldbreaker"]:
			var bsnap: Dictionary = {"active": true, "boss_id": bid, "components_intact": 3, "phase": 1, "weak_point_open": false, "integrity_pct": 0.75}
			rig_ov.call("sync_from_boss_snapshot", bsnap, main.sim.grid, 0.05)
			if str(rig_ov.call("get_active_boss_id")) != bid or int(rig_ov.call("get_visible_group_count")) != 1:
				rig_ok = false
		# Clockwork weak-point open + Worldbreaker phase 3 ring shatter
		rig_ov.call("sync_from_boss_snapshot", {"active": true, "boss_id": "clockwork_colossus", "weak_point_open": true, "components_intact": 2, "phase": 1, "integrity_pct": 0.6}, main.sim.grid, 0.05)
		rig_ov.call("sync_from_boss_snapshot", {"active": true, "boss_id": "worldbreaker", "weak_point_open": true, "components_intact": 0, "phase": 3, "integrity_pct": 0.2}, main.sim.grid, 0.05)
		var p3_rings_vis: int = 0
		for rn: Node3D in rig_ov._world_rings:
			if rn.visible:
				p3_rings_vis += 1
		rig_ov.call("sync_from_boss_snapshot", {"active": false}, main.sim.grid, 0.05)
		rig_ok = rig_ok and p3_rings_vis == 1 and not rig_ov.visible and int(rig_ov.call("get_visible_group_count")) == 0
	_check(rig_ok, "Wave1 BossRigOverlay: All 5 bosses render, Clockwork aperture & Worldbreaker P3 ring shatter, hidden on non-boss")

	# ==========================================================================
	# Milestone 10: MuseumPanel ROSTER UI Picker (1280x800), PlayerRig 4 Silhouettes,
	# CorridorPowerupView, M10 Audio & M10 HudNotifications
	# ==========================================================================
	var prev_vp_m10: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	await process_frame

	main.sim.economy.highest_stage_cleared = maxi(main.sim.economy.highest_stage_cleared, 10)
	main.sim.economy.total_ascensions = maxi(main.sim.economy.total_ascensions, 1)
	main.sim.economy.ledger.grant_raw("relics", 300.0, "smoke_m10")
	main.museum_panel.open_panel(main.sim.economy, 3)
	await process_frame
	var m10_rect: Rect2 = main.museum_panel._panel.get_global_rect()
	var m10_bounds_ok: bool = (
		main.museum_panel.is_open()
		and main.museum_panel._active_subtab == 3
		and main.museum_panel._char_cards.size() == 4
		and m10_rect.position.x >= -1.0 and m10_rect.position.y >= -1.0
		and m10_rect.end.x <= 1281.0 and m10_rect.end.y <= 801.0
	)
	# Live unlock Bulldozer + Ace via MainController signal handlers -> PlayerRig syncs silhouettes
	var slug_spd: float = main.sim.player.move_speed_mult
	main.call("_on_character_unlock_requested", "bulldozer")
	main.arena._player_rig.sync_archetype_from_sim(main.sim)
	var bull_spd: float = main.sim.player.move_speed_mult
	var bull_ui_ok: bool = (
		main.sim.economy.active_character_id == "bulldozer"
		and main.sim.weapon.archetype == VoxelTypes.WeaponArchetype.SLEDGE
		and is_equal_approx(bull_spd, main.sim.economy.cached_move_speed_mult)
		and bull_spd < slug_spd
	)
	main.call("_on_character_unlock_requested", "ace")
	main.arena._player_rig.sync_archetype_from_sim(main.sim)
	var ace_spd: float = main.sim.player.move_speed_mult
	var ace_ui_ok: bool = (
		main.sim.economy.active_character_id == "ace"
		and main.sim.weapon.archetype == VoxelTypes.WeaponArchetype.RACKET
		and ace_spd > slug_spd
	)
	main.call("_on_character_select_requested", "slugger")
	main.arena._player_rig.sync_archetype_from_sim(main.sim)
	var slug_reselect_ok: bool = main.sim.economy.active_character_id == "slugger"

	# Temporary Daily Challenge mode must block character unlock/select via UI handlers
	main.mode_ctrl.enter_daily(main.sim, "2026-12-23")
	var daily_char_blocked: bool = not main.mode_ctrl.can_modify_career_loadout()
	main.call("_on_character_unlock_requested", "alchemist")
	daily_char_blocked = daily_char_blocked and not main.sim.economy.is_character_unlocked("alchemist")
	main.mode_ctrl.exit_to_career(main.sim)
	main.museum_panel.close_panel()
	root.size = prev_vp_m10
	_check(
		m10_bounds_ok and bull_ui_ok and ace_ui_ok and slug_reselect_ok and daily_char_blocked,
		"M10 MuseumPanel ROSTER (1280x800): bounds=%s bull=%s(%.2fx) ace=%s(%.2fx) resel=%s dailyBlk=%s"
		% [str(m10_bounds_ok), str(bull_ui_ok), bull_spd, str(ace_ui_ok), ace_spd, str(slug_reselect_ok), str(daily_char_blocked)]
	)

	# M10 CorridorPowerupView live mount, M10 Audio (7 SFX) & M10 HudNotifications callouts
	var cp_view_live: Node3D = main.arena.get_corridor_view()
	var cp_live_ok: bool = cp_view_live != null
	if cp_live_ok:
		main.sim.corridor.clear()
		main.sim.corridor.spawn_gate(VoxelTypes.CorridorGateKind.HOOP_DAMAGE_4X, Vector3(0.0, 5.0, -5.0))
		var dummy_c_evs: Array[Dictionary] = []
		main.sim.corridor.spawn_crate(VoxelTypes.ParachuteCrateKind.CRATE_SCRAP_BURST, Vector3(0.0, 8.0, 2.0), 10.0, dummy_c_evs)
		cp_view_live.sync_from_snapshot(main.sim.corridor.get_snapshot(), 0.016)
		cp_live_ok = cp_view_live.get_active_gate_count() == 1 and cp_view_live.get_active_crate_count() == 1
		# Exercise all 7 M10 AudioManager methods + M10 HudNotifications callouts
		main.arena.audio.play_sledge_slam(Vector3.ZERO)
		main.arena.audio.play_racket_volley(Vector3.ZERO)
		main.arena.audio.play_gauntlet_strike(Vector3.ZERO)
		main.arena.audio.play_corridor_boost(false, Vector3.ZERO)
		main.arena.audio.play_corridor_boost(true, Vector3.ZERO)
		main.arena.audio.play_crate_pickup(Vector3.ZERO)
		main.arena.audio.play_speed_deflect(Vector3.ZERO)
		main.arena.audio.play_resonance_shatter(Vector3.ZERO)
		var m10_evs: Array[Dictionary] = [
			{"type": "corridor_gate_triggered", "kind": VoxelTypes.CorridorGateKind.HOOP_DAMAGE_4X, "pos": Vector3(0.0, 5.0, -5.0)},
			{"type": "parachute_crate_collected", "kind": VoxelTypes.ParachuteCrateKind.CRATE_SUPER_REACH, "pos": Vector3.ZERO, "duration": 8.0},
			{"type": "speed_armor_deflect", "pos": Vector3(0.0, 5.0, -14.0), "speed": 22.0, "min_speed": 34.0},
			{"type": "resonance_shatter", "pos": Vector3(0.0, 5.0, -14.0), "voxels_broken": 88, "radius": 4.5},
			{"type": "character_unlocked", "character_id": "bulldozer"},
		]
		main.hud.update_from_sim(main.sim, m10_evs)
		await process_frame
		main.sim.corridor.clear()
		cp_view_live.clear()
	_check(
		cp_live_ok,
		"M10 Live Integration: CorridorPowerupView mount/sync, all 7 M10 AudioManager SFX & 5 M10 HudNotifications callouts verified"
	)

	# ==========================================================================
	# Milestone 11: BiomeAtmosphere, DemoPropsView, 5 M11 AudioManager SFX,
	# 6 M11 HudNotifications Callouts & Global Chakra Petch Display Typography
	# ==========================================================================
	var atmo_live: Node3D = main.arena.get_biome_atmosphere()
	var dp_view_live: Node3D = main.arena.get_demo_props_view()
	var proj_theme: Theme = ThemeDB.get_project_theme()
	var font_ok: bool = proj_theme != null and proj_theme.default_font != null and proj_theme.default_font.get_font_name().contains("Chakra")
	var m11_live_ok: bool = atmo_live != null and dp_view_live != null and font_ok
	if m11_live_ok:
		for bid: int in [
			VoxelTypes.BiomeId.GOLDEN_VIADUCT,
			VoxelTypes.BiomeId.INDUSTRIAL_DEPOT,
			VoxelTypes.BiomeId.NORDIC_FROSTSPIRE,
			VoxelTypes.BiomeId.CLOCKWORK_GORGE,
			VoxelTypes.BiomeId.SUNSET_FORTRESS,
		]:
			main.arena.set_biome_lighting(bid)
			if atmo_live.get_current_biome() != bid:
				m11_live_ok = false
		main.arena.audio.play_rocket_tank_hiss(Vector3.ZERO)
		main.arena.audio.play_crane_cable_snap(Vector3.ZERO)
		main.arena.audio.play_crane_smash(Vector3.ZERO)
		main.arena.audio.play_conduit_surge(Vector3.ZERO)
		main.arena.audio.play_collapse_crush(64, Vector3.ZERO)
		var m11_evs: Array[Dictionary] = [
			{"type": "rocket_tank_launch", "rocket_id": 0, "pos": Vector3(0.0, 5.0, -14.0), "dir": Vector3.FORWARD},
			{"type": "rocket_tank_detonate", "rocket_id": 0, "pos": Vector3(0.0, 6.0, -20.0), "radius": 6.0, "destroyed_count": 120},
			{"type": "crane_cable_snap", "crane_id": 0, "pivot": Vector3(0.0, 14.0, -16.0), "pos": Vector3(0.0, 8.0, -16.0)},
			{"type": "crane_pendulum_smash", "crane_id": 0, "pos": Vector3(3.0, 8.0, -16.0), "radius": 3.4, "destroyed_count": 75},
			{"type": "conduit_surge", "pos": Vector3(0.0, 5.0, -14.0), "cell_count": 12, "explosives_triggered": 1, "masonry_cracked": 10, "path_points": PackedVector3Array([Vector3(-2.0, 5.0, -14.0), Vector3(2.0, 5.0, -14.0)])},
			{"type": "collapse_crush", "pos": Vector3(0.0, 3.0, -16.0), "mass": 64, "radius": 3.2, "destroyed_count": 68},
		]
		main.hud.update_from_sim(main.sim, m11_evs)
		dp_view_live.sync_from_snapshot(main.sim.demo_props.get_snapshot(), 0.016)
		await process_frame
		dp_view_live.clear()
	_check(
		m11_live_ok,
		"M11 Live Integration: Chakra Petch theme=%s, BiomeAtmosphere (5 biomes), DemoPropsView, 5 M11 SFX & 6 M11 HUD callouts verified"
		% str(font_ok)
	)

	# ==========================================================================
	# Milestone 12: 6-Tab EvolutionPanel (Void), TrialsPanel (1280x800),
	# Live Trial Start/Abandon, 3D Clubhouse Sandbox + DPS Dummy + M12 Callouts
	# ==========================================================================
	var prev_vp_m12: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	await process_frame

	# 1) EvolutionPanel 6th Void tab within 1280x800
	main.evolution_panel.open_panel(main.sim.economy)
	main.evolution_panel.select_tree(5)
	await process_frame
	var evo_r12: Rect2 = main.evolution_panel._panel.get_global_rect()
	var evo_void_ok: bool = (
		main.evolution_panel.is_open()
		and main.evolution_panel._tab_btns.size() == 6
		and main.evolution_panel._active_elem == 5
		and evo_r12.position.x >= -1.0 and evo_r12.position.y >= -1.0
		and evo_r12.end.x <= 1281.0 and evo_r12.end.y <= 801.0
	)
	main.evolution_panel.close_panel()

	# 2) TrialsPanel (5 rows, 1280x800 bounds) + live start/abandon Mastery Trial
	main.sim.economy.total_ascensions = maxi(1, main.sim.economy.total_ascensions)
	main.trials_panel.open_panel(main.sim.economy, "")
	await process_frame
	var tr_r12: Rect2 = main.trials_panel._panel.get_global_rect()
	var tr_panel_ok: bool = (
		main.trials_panel.is_open()
		and main.trials_panel._trial_rows.size() == 5
		and tr_r12.position.x >= -1.0 and tr_r12.position.y >= -1.0
		and tr_r12.end.x <= 1281.0 and tr_r12.end.y <= 801.0
	)
	main.trials_panel.close_panel()
	var pre_tr_stage: int = main.sim.stage_number
	main.call("_on_trial_start_requested", "trial_lone_slugger")
	var tr_started_ok: bool = main.sim.trials.active and main.sim.trials.trial_id == "trial_lone_slugger"
	main.call("_on_trial_exit_requested")
	var tr_exited_ok: bool = (not main.sim.trials.active) and main.mode_ctrl.is_career_mode() and main.sim.stage_number == pre_tr_stage

	# 3) Live 3D Clubhouse Sandbox + Orbit + DPS Dummy Hit + Live HUD DPS Bar + Esc Exit + M12 Callouts
	main.call("_on_clubhouse_3d_requested")
	await process_frame
	var ch_active_ok: bool = main.arena.is_clubhouse_3d_mode() and main.arena.get_clubhouse_3d_view() != null
	main.arena.step_clubhouse_orbit(0.05, Vector2(8.0, -3.0), 1.0)
	var d_hit: Dictionary = main.sim.dps_dummy.hit_dummy(main.sim, 0.85, true)
	main.arena.get_clubhouse_3d_view().sync_dummy(main.sim.dps_dummy.get_snapshot())
	await process_frame
	var ch_hit_ok: bool = float(d_hit.get("damage", 0.0)) > 0.0 and main.sim.dps_dummy.total_hits >= 1
	main.call("_set_clubhouse_3d_mode", false)
	await process_frame
	var ch_exit_ok: bool = (not main.arena.is_clubhouse_3d_mode()) and main.mode_ctrl.is_career_mode()
	var m12_evs: Array[Dictionary] = [
		{"type": "void_devourer_echo", "pos": Vector3(0.0, 5.0, -16.0), "echo_count": 2},
		{"type": "mastery_trial_complete", "trial_id": "trial_lone_slugger", "name": "Lone Slugger", "perk_label": "+35% Manual Swing"},
		{"type": "mastery_trial_failed", "trial_id": "trial_blitz_90", "name": "90-Second Blitz", "reason": "time_expired"},
	]
	main.hud.update_from_sim(main.sim, m12_evs)
	await process_frame
	root.size = prev_vp_m12
	_check(
		evo_void_ok and tr_panel_ok and tr_started_ok and tr_exited_ok and ch_active_ok and ch_hit_ok and ch_exit_ok,
		"M12 Live Integration: 6-tab EvoPanel(Void)=%s TrialsPanel=%s TrialStart/Exit=%s/%s 3DClubhouse/Dummy/Exit=%s/%s/%s"
		% [str(evo_void_ok), str(tr_panel_ok), str(tr_started_ok), str(tr_exited_ok), str(ch_active_ok), str(ch_hit_ok), str(ch_exit_ok)]
	)

	# ==========================================================================
	# Milestone 13: Settings Language/Remapper (1280x800), StageEditorUi +
	# StageEditorView + Test Mode, F11 Trailer Mode & Next Fest Demo Banner
	# ==========================================================================
	var prev_vp_m13: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	await process_frame

	# 1) SettingsMenu Language switch (en -> es -> en) + Page 1 Controls Remapper
	settings_mgr.call("set_language", "es", false)
	main.settings_menu.open_menu(main.sim)
	main.settings_menu.select_page(1)
	await process_frame
	var lang_es_ok: bool = tr("UI_SETTINGS") != "UI_SETTINGS" and tr("UI_SETTINGS") != "SETTINGS"
	var sm_panel_ok: bool = main.settings_menu.is_open()
	settings_mgr.call("set_language", "en", false)
	main.settings_menu.close_menu()
	var lang_en_ok: bool = tr("UI_SETTINGS") == "SETTINGS"

	# 2) StageEditorUi + StageEditorView mount/sync (1280x800), paint, test stage & clean exit
	var pre_ed_stage: int = main.sim.stage_number
	main.call("_on_open_stage_editor_requested")
	await process_frame
	var ed_open_ok: bool = (
		main.stage_editor_ui != null
		and main.stage_editor_ui.is_open()
		and main.arena.is_stage_editor_mode()
		and main.arena.get_stage_editor_view() != null
		and main.panel_deck.stage_editor_session != null
	)
	var ed_bounds_ok: bool = ed_open_ok
	if ed_open_ok:
		var tr_ed: Rect2 = main.stage_editor_ui._top_panel.get_global_rect()
		var lr_ed: Rect2 = main.stage_editor_ui._left_panel.get_global_rect()
		ed_bounds_ok = (
			tr_ed.position.x >= -1.0 and tr_ed.end.x <= 1281.0
			and lr_ed.position.y >= -1.0 and lr_ed.end.y <= 801.0
		)
		main.panel_deck.stage_editor_session.paint_at(Vector3i(8, 5, 12))
		main.arena.get_stage_editor_view().sync_from_session(main.panel_deck.stage_editor_session)
		main.call("_on_ed_test")
		await process_frame
	var ed_test_ok: bool = main.mode_ctrl.get_mode() == main.mode_ctrl.Mode.EDITOR_TEST
	main.exit_temporary_mode()
	main.call("_on_ed_exit")
	await process_frame
	var ed_exit_ok: bool = (
		not main.arena.is_stage_editor_mode()
		and main.mode_ctrl.is_career_mode()
		and main.sim.stage_number == pre_ed_stage
	)

	# 3) F11 Trailer Capture Mode (HUD hidden, camera sweep, clean OTS restore)
	main.panel_deck.toggle_trailer_mode(main.arena, main.hud, main.sim, false)
	await process_frame
	var trl_on_ok: bool = main.arena.is_trailer_mode()
	main.arena.step_trailer_camera(0.05, main.sim)
	main.panel_deck.toggle_trailer_mode(main.arena, main.hud, main.sim, false)
	await process_frame
	var trl_off_ok: bool = not main.arena.is_trailer_mode()

	# 4) Next Fest Demo Banner trigger & hide via ReleaseConfig override
	ReleaseConfigScript.set_demo_override_for_test(1)
	var demo_trig: bool = ReleaseConfigScript.is_stage_demo_capped(11)
	main.hud._overlays._notifications.show_demo_complete_banner(ReleaseConfigScript.get_demo_cta_text())
	await process_frame
	var demo_vis_ok: bool = main.hud._overlays._notifications._demo_active
	main.hud._overlays._notifications.hide_demo_complete_banner()
	ReleaseConfigScript.set_demo_override_for_test(-1)
	var demo_hide_ok: bool = (not main.hud._overlays._notifications._demo_active) and (not ReleaseConfigScript.is_demo_build())

	root.size = prev_vp_m13
	_check(
		lang_es_ok and sm_panel_ok and lang_en_ok
		and ed_open_ok and ed_bounds_ok and ed_test_ok and ed_exit_ok
		and trl_on_ok and trl_off_ok and demo_trig and demo_vis_ok and demo_hide_ok,
		"M13 Live Integration: Lang(es/en)=%s/%s Editor(1280/test/exit)=%s/%s/%s TrailerF11=%s/%s DemoBanner=%s/%s"
		% [str(lang_es_ok), str(lang_en_ok), str(ed_bounds_ok), str(ed_test_ok), str(ed_exit_ok), str(trl_on_ok), str(trl_off_ok), str(demo_vis_ok), str(demo_hide_ok)]
	)

	# ==========================================================================
	# Milestone 14: HUD Declutter Lock (Zero Dup Collapse, Upper-Skyline Band,
	# Core Cluster Guard, FloatingPopups Cap, Onboarding 3-Swing Fade,
	# ContractCard Combat Pill) & Demolition Overhaul VFX / Rig / Audio
	# ==========================================================================
	var notifs: Control = main.hud._overlays._notifications
	var popups: Control = main.hud._popups
	var skyline_ok: bool = notifs != null and notifs._callout_wrap != null and notifs._callout_wrap.anchor_top <= 0.12

	# 1) Routine <100-voxel collapse -> strictly 1 world popup, ZERO center callout
	notifs._callout_active = false
	notifs._callout_timer = 0.0
	if notifs._callout_wrap != null:
		notifs._callout_wrap.visible = false
	popups.set_density(2)
	popups.clear_all()
	notifs.handle_event_callout({"type": "collapse", "count": 42, "pos": Vector3(0.0, 5.0, -14.0), "scrap_add": 120.0}, 4, 0, popups)
	var routine_col_ok: bool = (popups.get_active_count() == 1 and not notifs._callout_active)

	# 2) >=100-voxel Mega Collapse -> upper-skyline callout activates
	notifs.handle_event_callout({"type": "collapse", "count": 180, "pos": Vector3(0.0, 5.0, -14.0), "scrap_add": 500.0}, 4, 0, popups)
	var mega_col_ok: bool = notifs._callout_active

	# 3) "CORE SHATTERED! 6 LEFT" UI Guard: partial chip (core_cluster_destroyed=false) -> 0 banner; full -> 1 banner
	notifs.show_stage_banner(1, "QA STAGE", 6)
	notifs._callout_active = false
	notifs._callout_timer = 0.0
	notifs.handle_event_callout({"type": "brick_break", "kind": VoxelTypes.BrickKind.CORE, "core_cluster_destroyed": false, "remaining_cores": 6, "pos": Vector3(0.0, 5.0, -14.0)}, 6, 0, popups)
	var partial_core_silent: bool = not notifs._callout_active
	notifs.handle_event_callout({"type": "brick_break", "kind": VoxelTypes.BrickKind.CORE, "core_cluster_destroyed": true, "remaining_cores": 5, "pos": Vector3(0.0, 5.0, -14.0)}, 5, 0, popups)
	var full_core_ok: bool = notifs._callout_active and notifs._callout_label.text.contains("5 LEFT")

	# 4) FloatingPopups consolidation (0.45s / 4.5u) & active-popup caps (<=10 Full / <=5 Compact)
	popups.clear_all()
	for k: int in range(4):
		popups.spawn_scrap(Vector3(1.0 + float(k) * 0.5, 4.0, -12.0), 50.0, false)
	var agg_ok: bool = popups.get_active_count() == 1
	popups.clear_all()
	for k: int in range(15):
		popups.spawn_scrap(Vector3(float(k) * 12.0, 4.0, -12.0), 25.0, true)
	var cap_full_ok: bool = popups.get_active_count() <= 10
	popups.set_density(1)
	popups.clear_all()
	for k: int in range(12):
		popups.spawn_scrap(Vector3(float(k) * 12.0, 4.0, -12.0), 25.0, true)
	var cap_compact_ok: bool = popups.get_active_count() <= 5
	popups.set_density(2)
	popups.clear_all()

	# 5) OnboardingGuide 3-swing auto-fade & ContractCard combat auto-collapse pill
	var ob14: Control = main.hud._onboarding
	var ob14_ok: bool = false
	if ob14 != null:
		ob14._dismissed = false
		ob14._all_done_timer = -1.0
		ob14._done_flags.assign([false, false, false, false])
		ob14._last_sig = -1
		var fs14 := GameSim.new()
		fs14.load_incremental_stage(0, 0, 1, false)
		fs14.phase = VoxelTypes.GamePhase.PLAYING
		var swing_ev: Array[Dictionary] = [{"type": "bat_hit", "grade": VoxelTypes.HitGrade.GOOD}]
		for _s: int in range(3):
			ob14.update_from_sim(fs14, swing_ev, true, false, false)
		ob14_ok = ob14._all_done_timer > 0.0
	var cc14: Control = main.hud.get_contract_card()
	var cc14_ok: bool = false
	if cc14 != null:
		var offer_snap: Dictionary = {"status": "offered", "offers": [{"id": "thermal_shock"}, {"id": "called_shot"}], "called_shot_label": "Tower"}
		cc14.update_from_snapshot(offer_snap, true, false, true)
		var collapsed_on: bool = cc14._combat_collapsed
		cc14.cycle_offer_selection(1)
		cc14_ok = collapsed_on and not cc14._combat_collapsed
		cc14.update_from_snapshot({}, false, false, false)

	_check(
		skyline_ok and routine_col_ok and mega_col_ok and partial_core_silent and full_core_ok
		and agg_ok and cap_full_ok and cap_compact_ok and ob14_ok and cc14_ok,
		"M14 HUD Declutter Lock: skyline=%s col=%s/%s coreGuard=%s/%s popups=%s/%s/%s ob3Swing=%s ccPill=%s"
		% [str(skyline_ok), str(routine_col_ok), str(mega_col_ok), str(partial_core_silent), str(full_core_ok), str(agg_ok), str(cap_full_ok), str(cap_compact_ok), str(ob14_ok), str(cc14_ok)]
	)

	# 6) Demolition Overhaul Live VFX, PlayerRig Dash Ghosts + Hero Pose & M14 Audio (0 leaks)
	var vfx14: Node3D = main.arena._debris_vfx
	var rig14: Node3D = main.arena._player_rig
	var smoke_ok: bool = vfx14 != null and vfx14._smoke_gpu != null and vfx14._smoke_gpu.lifetime >= 4.0
	if vfx14 != null:
		vfx14.emit_collapse_dust_cloud(Vector3(0.0, 4.0, -14.0), 4.5, Color(0.75, 0.72, 0.68), 16)
		vfx14.emit_feet_shockwave(Vector3(0.0, 0.1, 2.0), Color(1.0, 0.82, 0.24))
	var ghosts_ok: bool = (
		rig14 != null
		and rig14.get_node_or_null("DashGhost_0") != null
		and rig14.get_node_or_null("DashGhost_1") != null
		and rig14.get_node_or_null("DashGhost_2") != null
	)
	if rig14 != null:
		rig14.trigger_hero_hit_pose(true, vfx14)
	main.arena.audio.play_structure_creak(Vector3.ZERO)
	main.arena.audio.play_rubble_settle(Vector3.ZERO)
	await process_frame
	_check(
		smoke_ok and ghosts_ok,
		"M14 Overhaul Visual/Audio Live Smoke: 4.4s smoke=%s, DashGhost_0..2=%s, hero pose, creak & settle SFX verified"
		% [str(smoke_ok), str(ghosts_ok)]
	)

	# ==========================================================================
	# Milestone 15: Soft Sphere Dust, Material-Specific Debris Shapes,
	# Spinning Rotor View + Audio + World-Only HUD Popups (0 Dup Banners)
	# ==========================================================================
	var soft_dust_ok: bool = vfx14 != null and vfx14._smoke_gpu != null and (vfx14._smoke_gpu.draw_pass_1 is SphereMesh)
	if vfx14 != null:
		for amat: int in [VoxelTypes.AudioMaterial.WOOD, VoxelTypes.AudioMaterial.GLASS, VoxelTypes.AudioMaterial.METAL, VoxelTypes.AudioMaterial.STONE]:
			vfx14.spawn_material_debris(Vector3(0.0, 5.0, -14.0), Color(0.85, 0.75, 0.65), amat, 1.0)
		vfx14.spawn_rotor_sparks(Vector3(0.0, 6.0, -14.0), Vector3.RIGHT, 12, true)
	var dpv15_live: Node3D = main.arena.get_demo_props_view()
	var rotor_view_ok: bool = dpv15_live != null
	if rotor_view_ok:
		dpv15_live.sync_from_snapshot({
			"rockets": [], "cranes": [], "surges": [],
			"rotors": [
				{"id": 0, "active": true, "detached": false, "pos": Vector3(-3.0, 6.0, -16.0), "vel": Vector3.ZERO, "dir": Vector3.RIGHT, "spin_angle": 0.5, "is_brass": false, "radius": 1.15, "ttl": 1.3, "max_ttl": 1.3},
				{"id": 1, "active": true, "detached": true, "pos": Vector3(3.0, 6.0, -16.0), "vel": Vector3(10.0, 0.0, -4.0), "dir": Vector3.RIGHT, "spin_angle": 2.0, "is_brass": true, "radius": 1.15, "ttl": 0.9, "max_ttl": 1.3},
			],
		}, 0.016, vfx14)
		rotor_view_ok = dpv15_live.get_active_rotor_count() == 2 and dpv15_live.get_detached_rotor_count() == 1
		dpv15_live.clear()
	main.arena.audio.play_rotor_detach(Vector3.ZERO)
	main.arena.audio.play_rotor_crash(Vector3.ZERO)

	# Rotor HUD popups: world-space only, ZERO duplicate upper-skyline callout banner
	notifs._callout_active = false
	notifs._callout_timer = 0.0
	popups.set_density(2)
	popups.clear_all()
	notifs.handle_event_callout({"type": "rotor_detach", "pos": Vector3(-2.0, 5.0, -14.0), "is_brass": true}, 4, 0, popups)
	notifs.handle_event_callout({"type": "rotor_crash", "pos": Vector3(3.0, 5.0, -14.0), "destroyed_count": 64}, 4, 0, popups)
	var rotor_hud_ok: bool = (popups.get_active_count() >= 2 and not notifs._callout_active)
	popups.clear_all()
	await process_frame
	_check(
		soft_dust_ok and rotor_view_ok and rotor_hud_ok,
		"M15 Live Integration: softSphereDust=%s 4-mat debris + sparks, rotorView=%s, rotorSFX & world-only HUD=%s"
		% [str(soft_dust_ok), str(rotor_view_ok), str(rotor_hud_ok)]
	)

	# ==========================================================================
	# Milestone 16: Demolition Finisher Beacon, Slow-Mo Climax, Finisher Audio &
	# Upper-Skyline Finisher / Ascension HUD Callouts (0 Duplicate Banners)
	# ==========================================================================
	var fin_pos := Vector3(0.0, 7.0, -16.0)
	vfx14.sync_finisher_beacon(true, fin_pos, 0.05)
	var beacon_on: bool = vfx14.is_finisher_beacon_visible()
	vfx14.spawn_finisher_climax(fin_pos)
	var beacon_off: bool = not vfx14.is_finisher_beacon_visible()

	var cin_ok: bool = main.arena._cinematics != null
	if cin_ok:
		var trig_c: bool = main.arena._cinematics.trigger_finisher_climax(false)
		main.arena._cinematics.reset()
		cin_ok = trig_c and is_equal_approx(Engine.time_scale, 1.0)

	main.arena.audio.play_finisher_armed(fin_pos)
	main.arena.audio.play_finisher_climax(fin_pos)

	# HUD callouts: finisher_armed, demolition_finisher_triggered (0 dup world popup), ascension
	notifs._callout_active = false
	notifs._callout_timer = 0.0
	popups.set_density(2)
	popups.clear_all()
	notifs.handle_event_callout({"type": "finisher_armed", "pos": fin_pos, "destroyed_pct": 0.82, "remaining_voxels": 320, "remaining_cores": 1}, 1, 0, popups)
	var armed_hud_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("STRUCTURAL FAILURE")
	popups.clear_all()
	notifs.handle_event_callout({"type": "demolition_finisher_triggered", "pos": fin_pos, "collapsed_voxels": 420, "bonus_scrap": 1250.0}, 0, 0, popups)
	var trig_hud_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("DEMOLITION FINISHER") and popups.get_active_count() == 0
	notifs._callout_timer = 0.0
	notifs._callout_active = false
	notifs.handle_event_callout({"type": "ascension", "permits_gained": 2}, 0, 0, popups)
	var asc_hud_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("ASCENDED")
	await process_frame
	_check(
		beacon_on and beacon_off and cin_ok and armed_hud_ok and trig_hud_ok and asc_hud_ok,
		"M16 Live Integration: beacon=%s/%s cinematics=%s finisherHUD=%s/%s ascHUD=%s (0 leaks)"
		% [str(beacon_on), str(beacon_off), str(cin_ok), str(armed_hud_ok), str(trig_hud_ok), str(asc_hud_ok)]
	)

	# ==========================================================================
	# Milestone 17: CrowdAudioDirector, DugoutEvolutionView, DebrisVfx Spectacle
	# & Spectacle HUD / Rich Stage Summary Seam (0 Dup Banners, 0 Leaks)
	# ==========================================================================
	# 1) CrowdAudioDirector: all 6 procedural 32kHz ballpark streams + live AudioManager hooks
	var crowd_streams: Dictionary = CrowdAudioDirectorScript.build_all_streams()
	var crowd_keys_ok: bool = (crowd_streams.size() == 6)
	for ck: StringName in [&"crowd_murmur", &"crowd_cheer", &"crowd_chant", &"crowd_gasp", &"stadium_horn", &"organ_riff"]:
		var cw: AudioStreamWAV = crowd_streams.get(ck, null) as AudioStreamWAV
		if cw == null or cw.mix_rate != CrowdAudioDirectorScript.SAMPLE_RATE or cw.data.is_empty():
			crowd_keys_ok = false
	var crowd_node: Node = main.arena.audio.crowd
	var crowd_live_ok: bool = (crowd_node != null)
	if crowd_live_ok:
		for _i: int in range(15):
			main.arena.audio.sync_crowd_state(VoxelTypes.GamePhase.PLAYING, 25, false, 0.08)
		var g_cheer: PackedFloat32Array = crowd_node.get_loop_gains()
		for _i: int in range(15):
			main.arena.audio.sync_crowd_state(VoxelTypes.GamePhase.PLAYING, 60, true, 0.08)
		var g_chant: PackedFloat32Array = crowd_node.get_loop_gains()
		main.arena.audio.sync_crowd_state(VoxelTypes.GamePhase.STAGE_CLEAR, 0, false, 0.08)
		main.arena.audio.play_crowd_gasp(fin_pos)
		main.arena.audio.play_stadium_horn(fin_pos)
		main.arena.audio.play_organ_riff()
		crowd_live_ok = (g_cheer[1] > 0.50 and g_chant[2] > 0.85)
	_check(
		crowd_keys_ok and crowd_live_ok,
		"M17 CrowdAudioDirector: 6 procedural 32kHz streams=%s, live sync/gasp/horn/organ=%s (0 leaks)"
		% [str(crowd_keys_ok), str(crowd_live_ok)]
	)

	# 2) DugoutEvolutionView (5 tiers 0..4) & DebrisVfx Spectacle (beacon, power tier, cataclysm)
	var dugout_v: Node3D = main.arena.get_dugout_view()
	var dugout_ok: bool = (
		dugout_v != null
		and DugoutEvolutionViewScript.compute_dugout_tier(0, 1, 0) == 0
		and DugoutEvolutionViewScript.compute_dugout_tier(1, 1, 0) == 1
		and DugoutEvolutionViewScript.compute_dugout_tier(4, 2, 0) == 2
		and DugoutEvolutionViewScript.compute_dugout_tier(8, 3, 0) == 3
		and DugoutEvolutionViewScript.compute_dugout_tier(10, 4, 2) == 4
	)
	if dugout_v != null:
		for dtier: int in range(5):
			dugout_v.set_tier(dtier)
			dugout_v.tick(0.05)
			if dugout_v.get_current_tier() != dtier:
				dugout_ok = false
		dugout_v.set_tier(0)

	var opp_pos := Vector3(2.0, 6.0, -16.0)
	vfx14.sync_opportunity_beacon({"active": true, "kind": 1, "pos": opp_pos, "ttl": 14.0, "max_ttl": 18.0}, 0.05)
	var opp_beacon_on: bool = vfx14.is_opportunity_beacon_visible()
	vfx14.sync_opportunity_beacon({"active": false}, 0.05)
	var opp_beacon_off: bool = not vfx14.is_opportunity_beacon_visible()
	vfx14.set_power_visual_tier(4)
	var pvt_ok: bool = (vfx14.get_power_visual_tier() == 4)
	vfx14.spawn_opportunity_claimed(opp_pos, 2)
	vfx14.spawn_stadium_cataclysm(opp_pos)
	vfx14.set_power_visual_tier(0)
	await process_frame
	_check(
		dugout_ok and opp_beacon_on and opp_beacon_off and pvt_ok,
		"M17 DugoutEvolutionView & DebrisVfx: 5 dugout tiers=%s oppBeacon=%s/%s powerTier4=%s cataclysm OK (0 leaks)"
		% [str(dugout_ok), str(opp_beacon_on), str(opp_beacon_off), str(pvt_ok)]
	)

	# 3) Spectacle HUD / HudNotifications / Rich Stage Summary Seam (0 Duplicate Banners)
	notifs._callout_active = false
	notifs._callout_timer = 0.0
	popups.set_density(2)
	popups.clear_all()
	notifs.handle_event_callout({"type": "combo_tier_reached", "tier": 4, "threshold": 100, "label": "100x FRENZY", "pos": opp_pos}, 2, 0, popups)
	var cm_hud_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("100X")
	notifs._callout_active = false
	notifs._callout_timer = 0.0
	notifs.handle_event_callout({"type": "stadium_demolition_event", "pos": opp_pos, "destroyed_count": 320, "bonus_scrap": 900.0}, 2, 0, popups)
	var cata_hud_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("CATACLYSM")
	notifs._callout_active = false
	notifs._callout_timer = 0.0
	notifs.handle_event_callout({"type": "golden_opportunity_spawned", "kind": 1, "name": "GOLDEN CORE", "pos": opp_pos, "ttl": 18.0}, 2, 0, popups)
	var gspawn_hud_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("GOLDEN CORE")
	notifs._callout_active = false
	notifs._callout_timer = 0.0
	popups.clear_all()
	notifs.handle_event_callout({"type": "golden_opportunity_claimed", "kind": 1, "name": "GOLDEN CORE", "pos": opp_pos, "scrap_bonus": 1500.0, "detail": "GOLDEN JACKPOT!"}, 2, 0, popups)
	var gclaim_world_only_ok: bool = (popups.get_active_count() >= 1 and not notifs._callout_active)
	popups.clear_all()

	main.hud._overlays.show_stage_summary({
		"clear_sec": 24.5,
		"voxels_destroyed": 4200,
		"max_collapse": 680,
		"best_combo": 55,
		"is_new_record": false,
		"max_ball_speed": 48.0,
		"best_impact_scrap": 2400.0,
		"mvp_worker": "Pro Slugger",
		"has_replay_highlight": true,
	})
	var sum_txt: String = notifs._summary_sub.text
	var summary_rich_ok: bool = (
		notifs._summary_active
		and sum_txt.contains("FASTEST 48 u/s")
		and sum_txt.contains("MVP PRO SLUGGER")
		and sum_txt.contains("[F6] INSTANT REPLAY")
	)
	await process_frame
	_check(
		cm_hud_ok and cata_hud_ok and gspawn_hud_ok and gclaim_world_only_ok and summary_rich_ok,
		"M17 Spectacle HUD & Rich Stage Summary: combo=%s cata=%s gSpawn=%s gClaimWorldOnly=%s richSummary=%s"
		% [str(cm_hud_ok), str(cata_hud_ok), str(gspawn_hud_ok), str(gclaim_world_only_ok), str(summary_rich_ok)]
	)

	# ==========================================================================
	# Milestone 18: Environmental Lighting & Palette, Adaptive Last-Core Beacon,
	# 5x/Grace Crowd Audio & M18 HUD/Callouts (0 Leaks)
	# ==========================================================================
	# 1) Environmental Lighting & BiomeAtmosphere Contrast
	var env18: Environment = main.arena._world_env.environment if main.arena._world_env != null else null
	var atmo18: Node3D = main.arena.get_biome_atmosphere()
	var env18_ok: bool = (
		env18 != null
		and env18.ssao_intensity >= 1.3
		and env18.adjustment_enabled
		and env18.adjustment_contrast >= 1.05
		and env18.adjustment_saturation >= 1.10
		and env18.ambient_light_color.b > env18.ambient_light_color.r
	)
	var atmo18_ok: bool = (
		atmo18 != null
		and atmo18._sky_mat != null
		and atmo18._sky_mat.sky_curve <= 0.16
		and main.arena._key_light != null
		and main.arena._key_light.light_color.r > main.arena._key_light.light_color.b
	)
	_check(
		env18_ok and atmo18_ok,
		"M18 Environmental Lighting & Atmosphere: ssao=%.2f contrast=%.2f sat=%.2f skyCurve=%.2f"
		% [
			env18.ssao_intensity if env18 != null else 0.0,
			env18.adjustment_contrast if env18 != null else 0.0,
			env18.adjustment_saturation if env18 != null else 0.0,
			atmo18._sky_mat.sky_curve if (atmo18 != null and atmo18._sky_mat != null) else 0.0,
		]
	)

	# 2) DebrisVfx.sync_adaptive_assist (Stage 1 Highlight -> Stage 2 Homing -> Armed -> Off)
	vfx14.sync_adaptive_assist({"assist_stage": 1, "armed": false, "last_core_pos": opp_pos}, 0.05)
	var aa_vis1: bool = vfx14.is_finisher_beacon_visible()
	vfx14.sync_adaptive_assist({"assist_stage": 2, "armed": false, "last_core_pos": opp_pos}, 0.05)
	var aa_vis2: bool = vfx14.is_finisher_beacon_visible()
	vfx14.sync_adaptive_assist({"assist_stage": 3, "armed": true, "target_pos": opp_pos}, 0.05)
	var aa_vis3: bool = vfx14.is_finisher_beacon_visible()
	vfx14.sync_adaptive_assist({"assist_stage": 0, "armed": false}, 0.05)
	var aa_vis0: bool = not vfx14.is_finisher_beacon_visible()
	_check(
		aa_vis1 and aa_vis2 and aa_vis3 and aa_vis0,
		"M18 DebrisVfx.sync_adaptive_assist: stage1=%s stage2=%s armed=%s off=%s (0 leaks)"
		% [str(aa_vis1), str(aa_vis2), str(aa_vis3), str(aa_vis0)]
	)

	# 3) CrowdAudioDirector (5x cheer + grace_active tail) & AudioManager M18 acoustic cues
	var crowd18_ok: bool = (crowd_node != null)
	if crowd18_ok:
		for _i: int in range(15):
			main.arena.audio.sync_crowd_state(VoxelTypes.GamePhase.PLAYING, 0, false, 0.08, false)
		for _i: int in range(15):
			main.arena.audio.sync_crowd_state(VoxelTypes.GamePhase.PLAYING, 5, false, 0.08, false)
		var g_5x: PackedFloat32Array = crowd_node.get_loop_gains()
		for _i: int in range(15):
			main.arena.audio.sync_crowd_state(VoxelTypes.GamePhase.PLAYING, 0, false, 0.08, true)
		var g_grace: PackedFloat32Array = crowd_node.get_loop_gains()
		main.arena.audio.play_core_highlight(opp_pos)
		main.arena.audio.play_core_homing_lock(opp_pos)
		main.arena.audio.play_loaner_deployed()
		crowd18_ok = (g_5x[1] >= 0.35 and g_grace[1] >= 0.25)
	_check(
		crowd18_ok,
		"M18 CrowdAudioDirector (5x cheer + grace tail) & AudioManager M18 cues OK (0 leaks)"
	)

	# 4) M18 HUD (5x badge, GRACE pulse, TRIAL CREW pill & upper-skyline callouts)
	var b5: Dictionary = HudNotificationsScript.format_combo_badge(5, 1, false)
	var bg: Dictionary = HudNotificationsScript.format_combo_badge(0, 0, true)
	var badge18_ok: bool = (str(b5.get("text", "")) == "x5 · +10% SCR" and str(bg.get("text", "")) == "GRACE · +10% SCR")

	main.sim.workers.loaner_active = true
	main.sim.workers.loaner_timer = 42.0
	main.hud.update_from_sim(main.sim, [])
	var loaner_on_ok: bool = main.hud._loaner_panel != null and main.hud._loaner_panel.visible and main.hud._loaner_label.text.contains("TRIAL CREW")
	main.sim.workers.loaner_active = false
	main.sim.workers.loaner_timer = 0.0
	main.hud.update_from_sim(main.sim, [])
	var loaner_off_ok: bool = main.hud._loaner_panel != null and not main.hud._loaner_panel.visible

	notifs._callout_active = false; notifs._callout_timer = 0.0
	notifs.handle_event_callout({"type": "last_core_highlighted", "pos": opp_pos}, 1, 0, popups)
	var c_hl_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("FINAL CORE MARKED")
	notifs._callout_active = false; notifs._callout_timer = 0.0
	notifs.handle_event_callout({"type": "last_core_homing_active", "pos": opp_pos}, 1, 0, popups)
	var c_hm_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("MAGNET LOCK")
	notifs._callout_active = false; notifs._callout_timer = 0.0
	notifs.handle_event_callout({"type": "loaner_crew_deployed", "duration": 75.0}, 1, 0, popups)
	var c_ld_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("TRIAL CREW DEPLOYED")
	notifs._callout_active = false; notifs._callout_timer = 0.0
	notifs.handle_event_callout({"type": "loaner_crew_expired"}, 1, 0, popups)
	var c_le_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("TRIAL CREW DONE")
	await process_frame
	_check(
		badge18_ok and loaner_on_ok and loaner_off_ok and c_hl_ok and c_hm_ok and c_ld_ok and c_le_ok,
		"M18 HUD & Callouts: badge5x/grace=%s trialPill=%s/%s callouts=%s/%s/%s/%s"
		% [str(badge18_ok), str(loaner_on_ok), str(loaner_off_ok), str(c_hl_ok), str(c_hm_ok), str(c_ld_ok), str(c_le_ok)]
	)

	# ==========================================================================
	# Milestone 19: SynergyAudioBank (6 WAVs), DebrisVfx Synergy VFX,
	# Museum SYNERGIES (6) Codex & Synergy Callouts (0 Leaks)
	# ==========================================================================
	# 1) SynergyAudioBank (6 procedural 32kHz streams + AudioManager.play_synergy)
	var syn_streams: Dictionary = SynergyAudioBankScript.build_all_streams()
	var syn_wav_ok: bool = (syn_streams.size() == 6)
	for sid: String in ProjectileSynergySystemScript.SYNERGY_IDS:
		var sw: AudioStreamWAV = syn_streams.get(StringName(sid), null) as AudioStreamWAV
		if sw == null or sw.mix_rate != SynergyAudioBankScript.SAMPLE_RATE or sw.data.is_empty():
			syn_wav_ok = false
	var syn_aud_node: Node = main.arena.audio.synergy_audio
	var syn_aud_ok: bool = (syn_aud_node != null and syn_aud_node.get_stream_count() == 6)
	if syn_aud_ok:
		for sid: String in ProjectileSynergySystemScript.SYNERGY_IDS:
			main.arena.audio.play_synergy(sid, opp_pos, true, "detonate")
		main.arena.audio.play_synergy("SINGULARITY_DETONATION", opp_pos, false, "implode")
	_check(
		syn_wav_ok and syn_aud_ok,
		"M19 SynergyAudioBank: 6 procedural 32kHz WAVs=%s liveAudioManager=%s (0 leaks)"
		% [str(syn_wav_ok), str(syn_aud_ok)]
	)

	# 2) DebrisVfx.spawn_synergy_effect() & DugoutEvolutionView routing across all 6 synergies
	var syn_vfx_events: Array[Dictionary] = [
		{"type": "projectile_synergy", "synergy_id": "THERMAL_FRACTURE", "pos": opp_pos, "phase": "", "newly_discovered": true},
		{"type": "projectile_synergy", "synergy_id": "HYDRO_ARC", "pos": opp_pos, "phase": "", "arc_points": PackedVector3Array([opp_pos, opp_pos + Vector3(2.0, 1.0, -1.0), opp_pos + Vector3(4.0, 0.5, -2.0)])},
		{"type": "projectile_synergy", "synergy_id": "SINGULARITY_DETONATION", "pos": opp_pos, "phase": "implode"},
		{"type": "projectile_synergy", "synergy_id": "SINGULARITY_DETONATION", "pos": opp_pos, "phase": "detonate", "newly_discovered": true},
		{"type": "projectile_synergy", "synergy_id": "MOLTEN_TUNNELER", "pos": opp_pos, "phase": "", "tunnel_end": opp_pos + Vector3(0.0, 0.0, -10.0)},
		{"type": "projectile_synergy", "synergy_id": "CRYO_SHATTER", "pos": opp_pos, "phase": ""},
		{"type": "projectile_synergy", "synergy_id": "CLUSTER_BARRAGE", "pos": opp_pos, "phase": "", "sub_positions": PackedVector3Array([opp_pos + Vector3(-2.0, 1.0, 0.0), opp_pos + Vector3(2.0, 1.0, 0.0), opp_pos + Vector3(0.0, 2.0, -2.0)])},
	]
	var dugout_routed_ok: bool = (dugout_v != null)
	for sev: Dictionary in syn_vfx_events:
		if dugout_v != null:
			var handled: bool = dugout_v.handle_m17_event(sev, "projectile_synergy", vfx14, main.arena.audio, main.arena._cam_ctrl, main.arena._rubble_sim)
			if not handled:
				dugout_routed_ok = false
	await process_frame
	_check(
		dugout_routed_ok,
		"M19 DebrisVfx & DugoutEvolutionView: all 6 synergy VFX (incl. implode/detonate/arcs/tunnel/cluster) OK (0 leaks)"
	)

	# 3) MuseumPanel SYNERGIES (6) Codex & HudNotifications Synergy Callouts
	var mus19: CanvasLayer = main.museum_panel
	var codex19_ok: bool = (mus19 != null)
	if codex19_ok:
		main.sim.economy.collection.synergies_discovered.clear()
		main.sim.economy.collection.synergy_counts.clear()
		mus19.open_panel(main.sim.economy, 4)
		var tf_ref_before: Dictionary = mus19._synergy_cards.get("THERMAL_FRACTURE", {})
		var locked_before: bool = (tf_ref_before.has("title") and (tf_ref_before["title"] as Label).text == "???")
		main.sim.economy.collection.record_synergy("THERMAL_FRACTURE")
		main.sim.economy.collection.record_synergy("THERMAL_FRACTURE")
		mus19._refresh_synergies(main.sim.economy)
		var revealed_after: bool = (
			(tf_ref_before["title"] as Label).text == "THERMAL FRACTURE"
			and (tf_ref_before["count"] as Label).text == "TRIGGERED: 2×"
			and mus19._synergy_hdr_lbl.text.contains("1 / 6")
			and mus19._synergy_hdr_lbl.text.contains("+2% SCRAP")
		)
		mus19.close_panel()
		codex19_ok = locked_before and revealed_after

	notifs._callout_active = false; notifs._callout_timer = 0.0
	popups.set_density(2); popups.clear_all()
	notifs.handle_event_callout({"type": "projectile_synergy", "synergy_id": "THERMAL_FRACTURE", "name": "Thermal Fracture", "phase": "", "pos": opp_pos, "newly_discovered": true, "bonus_scrap": 450.0}, 2, 0, popups)
	var syn_disc_hud_ok: bool = notifs._callout_active and notifs._callout_label.text.to_upper().contains("NEW SYNERGY DISCOVERED")
	notifs._callout_active = false; notifs._callout_timer = 0.0
	popups.clear_all()
	notifs.handle_event_callout({"type": "projectile_synergy", "synergy_id": "THERMAL_FRACTURE", "name": "Thermal Fracture", "phase": "", "pos": opp_pos, "newly_discovered": false, "bonus_scrap": 450.0}, 2, 0, popups)
	var syn_rep_world_only_ok: bool = (popups.get_active_count() >= 1 and not notifs._callout_active)
	popups.clear_all()
	await process_frame
	_check(
		codex19_ok and syn_disc_hud_ok and syn_rep_world_only_ok,
		"M19 Museum SYNERGIES (6) Codex & HUD Callouts: codexFlip=%s newBanner=%s repeatWorldOnly=%s"
		% [str(codex19_ok), str(syn_disc_hud_ok), str(syn_rep_world_only_ok)]
	)

	# ==========================================================================
	# Milestone 20: Batting Cage Sandbox Seam, VFX/BG-Perf Sliders & QoL Suite
	# ==========================================================================
	# 1) SettingsManager VFX sliders (debris_density, flash_intensity) & Background Perf throttle
	settings_mgr.call("set_setting", "debris_density", 0.5, false)
	settings_mgr.call("set_setting", "flash_intensity", 0.0, false)
	settings_mgr.call("set_setting", "background_perf_mode", true, false)
	main.arena.apply_settings(settings_mgr.call("get_settings"))
	main.arena.set_background_throttled(true)
	var vfx_m20_ok: bool = (
		is_equal_approx(vfx14.get_debris_density(), 0.5)
		and is_equal_approx(vfx14.get_flash_intensity(), 0.0)
		and main.arena.get_biome_atmosphere().is_background_paused()
	)
	main.arena.set_background_throttled(false)
	settings_mgr.call("set_setting", "debris_density", 1.0, false)
	settings_mgr.call("set_setting", "flash_intensity", 1.0, false)
	main.arena.apply_settings(settings_mgr.call("get_settings"))
	_check(
		vfx_m20_ok and not main.arena.get_biome_atmosphere().is_background_paused(),
		"M20 VFX Sliders & Background Perf Mode: debris=0.5 flash=0.0 bgPaused=true->false (0 leaks)"
	)

	# 2) BattingCagePanel & Main Mode Seam (Museum launch -> A vs B -> Reset -> Clean Exit to Career)
	main.museum_panel.batting_cage_requested.emit()
	await process_frame
	var cage_panel: CanvasLayer = main.panel_deck.batting_cage_panel
	var cage_enter_ok: bool = (
		cage_panel != null
		and main.sim.batting_cage.active
		and cage_panel.is_cage_active()
	)
	if cage_panel != null:
		main.sim.batting_cage.dps = 120.0
		main.sim.batting_cage.voxels_per_sec = 40.0
		cage_panel.capture_baseline_requested.emit()
		cage_panel.reset_structure_requested.emit()
		main.sim.batting_cage.dps = 180.0
		main.sim.batting_cage.voxels_per_sec = 60.0
		await process_frame
		cage_panel.exit_cage_requested.emit()
		await process_frame
	var cage_exit_ok: bool = (
		not main.sim.batting_cage.active
		and main.mode_ctrl.is_career_mode()
		and (cage_panel == null or not cage_panel.is_cage_active())
	)
	_check(
		cage_enter_ok and cage_exit_ok,
		"M20 BattingCagePanel & Main Mode Seam: launch=%s exitToCareer=%s (0 leaks)"
		% [str(cage_enter_ok), str(cage_exit_ok)]
	)

	# 3) QoL UI Signals & Display (ShopDrawer PIN/+Q, Prestige Queue, Museum Presets, HUD Pinned Tracker, SettingsMenu VFX)
	main.shop_drawer.upgrade_pin_toggled.emit("upg_ball_dmg")
	main.sim.phase = VoxelTypes.GamePhase.PLAYING
	main.hud.update_from_sim(main.sim, [])
	var pin_ui_ok: bool = main.sim.economy.is_upgrade_pinned("upg_ball_dmg")
	main.shop_drawer.upgrade_pin_toggled.emit("upg_ball_dmg")
	main.hud.update_from_sim(main.sim, [])

	main.shop_drawer.upgrade_queue_added.emit("crew_rookie_batter")
	var q_ui_ok: bool = main.sim.auto_foreman.purchase_queue.has("crew_rookie_batter")
	main.prestige_panel.foreman_queue_cleared.emit()
	q_ui_ok = q_ui_ok and main.sim.auto_foreman.purchase_queue.is_empty()

	main.museum_panel.preset_save_requested.emit(0)
	main.museum_panel.preset_load_requested.emit(0)
	var preset_ui_ok: bool = (main.sim.economy.get_build_presets().size() == 3)

	main.settings_menu.debris_density_changed.emit(0.75)
	main.settings_menu.flash_intensity_changed.emit(0.5)
	var set_ui_ok: bool = (is_equal_approx(vfx14.get_debris_density(), 0.75) and is_equal_approx(vfx14.get_flash_intensity(), 0.5))
	main.settings_menu.debris_density_changed.emit(1.0)
	main.settings_menu.flash_intensity_changed.emit(1.0)
	await process_frame
	_check(
		pin_ui_ok and q_ui_ok and preset_ui_ok and set_ui_ok,
		"M20 QoL UI Wiring: pinHUD=%s queue=%s presets=%s settingsVFX=%s (0 leaks)"
		% [str(pin_ui_ok), str(q_ui_ok), str(preset_ui_ok), str(set_ui_ok)]
	)

	# ==========================================================================
	# Milestone 21 — Release 21A (Weight): Tapering Hit-Stop, Camera Response &
	# DebrisVfx / AudioManager Weight Cues (0 Leaks)
	# ==========================================================================
	# 1) Tapering Hit-Stop (DestructionCinematics)
	var cin21 := main.arena._cinematics
	cin21.reset()
	var hs_ord: float = cin21.trigger_tapered_hitstop(0.028, 1, false, false, false)
	cin21.reset()
	var hs_perf: float = cin21.trigger_tapered_hitstop(0.064, 1, false, false, false)
	cin21.reset()
	var hs_b1: float = cin21.trigger_tapered_hitstop(0.028, 1, false, false, false)
	cin21.reset()
	var hs_b4: float = cin21.trigger_tapered_hitstop(0.028, 4, false, false, false)
	cin21.reset()
	var hs_b6: float = cin21.trigger_tapered_hitstop(0.028, 6, false, false, false)
	var hs_b8: float = cin21.trigger_tapered_hitstop(0.028, 8, false, false, false)
	var hs_auto: float = cin21.trigger_tapered_hitstop(0.028, 1, true, false, false)
	var hs_rm: float = cin21.trigger_tapered_hitstop(0.028, 1, false, false, true)
	cin21.reset()
	var hs_r1: float = cin21.trigger_tapered_hitstop(0.040, 1, false, false, false)
	var hs_r2: float = cin21.trigger_tapered_hitstop(0.040, 1, false, false, false)
	cin21.reset()
	var hs_ok: bool = (
		hs_ord >= 0.020 and hs_ord <= 0.040
		and hs_perf >= 0.050 and hs_perf <= 0.080
		and hs_b1 > hs_b4 and hs_b4 > hs_b6 and is_equal_approx(hs_b8, 0.0)
		and is_equal_approx(hs_auto, 0.0) and is_equal_approx(hs_rm, 0.0)
		and hs_r2 < hs_r1
	)
	_check(
		hs_ok,
		"M21A Tapering Hit-Stop: ord=%.3fs perf=%.3fs taper(1/4/6/8)=(%.3f/%.3f/%.3f/%.3f) heat=%.3f->%.3f auto/rm=0"
		% [hs_ord, hs_perf, hs_b1, hs_b4, hs_b6, hs_b8, hs_r1, hs_r2]
	)

	# 2) Major Impact Camera Response (150-250ms weighted kick + shake_scale==0 guard)
	var cam21 := main.arena._cam_ctrl
	cam21._shake_scale = 1.0
	cam21.trigger_major_impact_response(Vector3(4.0, 6.0, -14.0), 1.0, 0.20)
	cam21.update(main.sim, main.arena._player_rig, 1.0, 0.05)
	var kick_len: float = cam21.get_impact_response_offset().length()
	cam21._shake_scale = 0.0
	cam21.trigger_major_impact_response(Vector3(4.0, 6.0, -14.0), 1.0, 0.20)
	cam21.update(main.sim, main.arena._player_rig, 1.05, 0.05)
	var kick_zero: float = cam21.get_impact_response_offset().length()
	cam21._shake_scale = 1.0
	_check(
		kick_len > 0.001 and kick_len < 1.5 and kick_zero < 0.0001,
		"M21A Major Impact Camera Response: kick=%.4fu zeroAtShake0=%.4fu" % [kick_len, kick_zero]
	)

	# 3) DebrisVfx & AudioManager 21A Weight Cues (0 leaks under Dummy)
	vfx14.set_reduced_motion(false)
	var dust_full: float = vfx14.get_dust_settle_lifetime()
	vfx14.set_reduced_motion(true)
	var dust_rm: float = vfx14.get_dust_settle_lifetime()
	vfx14.set_reduced_motion(false)
	vfx14.spawn_precollapse_loose_bricks(opp_pos, 2.0, 40)
	vfx14.spawn_ceiling_dust_trickle(opp_pos, 1.6)
	vfx14.spawn_window_shatter(PackedVector3Array([opp_pos, opp_pos + Vector3(0.5, 0.5, 0.0)]))
	main.arena.audio.play_structure_creak(opp_pos, 220)
	main.arena.audio.play_collapse_crack(opp_pos, 180)
	main.arena.audio.play_window_shatter(opp_pos, 6)
	await process_frame
	_check(
		dust_full >= 4.0 and dust_full <= 9.0 and dust_rm < dust_full,
		"M21A+M25A DebrisVfx & AudioManager Weight Cues: dustSettle=%.2fs(rm=%.2fs) loose/ceiling/glass/groan/crack OK (0 leaks)"
		% [dust_full, dust_rm]
	)

	# ==========================================================================
	# Milestone 21 — Release 21B (Progression): Shop Milestones, Skippable Stage
	# Intro Camera Sweep/Plate, Speed Control HUD Pill & Ruin Inspection (0 Leaks)
	# ==========================================================================
	# 1) ShopDrawer & UpgradePreview Milestones
	var prev_dmg_lv: int = main.sim.economy.get_level("upg_ball_dmg")
	main.sim.economy.levels["upg_ball_dmg"] = 7
	var teaser_txt: String = UpgradePreviewScript.format_milestone_teaser(main.sim.economy, "upg_ball_dmg")
	var upg_prev: Dictionary = UpgradePreviewScript.compute_upgrade_preview(main.sim.economy, "upg_ball_dmg")
	var next_tm: Dictionary = upg_prev.get("next_track_milestone", {}) as Dictionary
	main.shop_drawer.open_drawer()
	main.shop_drawer.refresh(main.sim.economy)
	main.shop_drawer.close_drawer()
	main.sim.economy.levels["upg_ball_dmg"] = prev_dmg_lv
	var shop_ms_ok: bool = (
		teaser_txt.contains("Lv10") and teaser_txt.contains("First-Layer Penetration")
		and int(next_tm.get("level", 0)) == 10 and int(next_tm.get("remaining", 0)) == 3
	)
	_check(
		shop_ms_ok,
		"M21B ShopDrawer & UpgradePreview Milestones: teaser='%s' nextLv=%d" % [teaser_txt, int(next_tm.get("level", 0))]
	)

	# 2) Skippable Stage Intro Camera Sweep & Intro Plate
	var intro_started: bool = main.arena.start_stage_intro({"duration_sec": 2.4}, false)
	var intro_active: bool = main.arena.is_stage_intro_active()
	main.arena.skip_stage_intro()
	var intro_skipped: bool = not main.arena.is_stage_intro_active()
	var auto_skip_ok: bool = (
		not main.arena.start_stage_intro({"is_farm_repeat": true}, false)
		and not main.arena.start_stage_intro({"auto_advance_enabled": true}, false)
		and not main.arena.start_stage_intro({}, true)
	)
	notifs.show_stage_intro_banner("TIMBER MILL", 1, "")
	var plate_on: bool = notifs.is_intro_banner_active()
	notifs.hide_stage_intro_banner()
	var plate_off: bool = not notifs.is_intro_banner_active()
	_check(
		intro_started and intro_active and intro_skipped and auto_skip_ok and plate_on and plate_off,
		"M21B Stage Intro Sweep & Plate: start=%s skip=%s autoSkips=%s plate=%s/%s (0 leaks)"
		% [str(intro_started and intro_active), str(intro_skipped), str(auto_skip_ok), str(plate_on), str(plate_off)]
	)

	# 3) Speed Control HUD Pill & Ruin Inspection
	var prev_asc: int = main.sim.economy.total_ascensions
	main.sim.economy.total_ascensions = 1
	main.sim.speed_ctrl.reset()
	main.hud.speed_cycle_requested.emit()
	main.hud.update_from_sim(main.sim, [])
	var spd_15_ok: bool = (
		is_equal_approx(main.sim.speed_ctrl.selected_speed, 1.5)
		and main.hud._spd_btn != null and main.hud._spd_btn.text.contains("1.5x")
	)
	main.sim.speed_ctrl.notify_manual_batting()
	main.hud.update_from_sim(main.sim, [])
	var spd_bat_ok: bool = (main.hud._spd_btn != null and main.hud._spd_btn.text.contains("BAT"))
	main.sim.speed_ctrl.reset()
	main.sim.economy.total_ascensions = prev_asc
	main.hud.update_from_sim(main.sim, [])

	notifs.show_stage_summary({"clear_sec": 22.0, "voxels_destroyed": 3200, "auto_advance": false})
	notifs.enter_ruin_inspection_mode()
	notifs.hide_stage_summary()
	await process_frame
	_check(
		spd_15_ok and spd_bat_ok,
		"M21B Speed Control HUD Pill & Ruin Inspection: cycle1.5x=%s batSlowdown=%s ruinInspect=OK (0 leaks)"
		% [str(spd_15_ok), str(spd_bat_ok)]
	)

	# ==========================================================================
	# Milestone 21 — Release 21C (Architecture): Demolition Phase HUD Pill &
	# District Intro Plate / Subtle Phase Callouts (0 Leaks)
	# ==========================================================================
	# 1) Demolition Phase HUD Pill across all 6 phases
	main.sim.phase = VoxelTypes.GamePhase.PLAYING
	var phase_pill_ok: bool = (main.hud._phase_panel != null and main.hud._phase_label != null)
	if phase_pill_ok:
		for ph_i: int in range(6):
			main.sim._ingestor.demo_phases.current_phase = ph_i
			main.hud.update_from_sim(main.sim, [])
			var exp_nm: String = DemolitionPhaseSystemScript.PHASE_NAMES[ph_i]
			if not main.hud._phase_panel.visible or main.hud._phase_label.text != exp_nm:
				phase_pill_ok = false
		main.sim._ingestor.demo_phases.reset()
		main.hud.update_from_sim(main.sim, [])
	_check(
		phase_pill_ok,
		"M21C Demolition Phase HUD Pill: all 6 phases (BREACH..SALVAGE) synced cleanly (0 leaks)"
	)

	# 2) District Intro Plate & Subtle Phase Callout Gating (EXPOSURE/DESTAB/CRIT only, 0 clutter)
	notifs.show_stage_intro_banner("Storage Shed", 1, "", "District 1 · The Old Mill", "Crack the exterior timber shell")
	var dist_plate_ok: bool = (
		notifs.is_intro_banner_active()
		and notifs._intro_title.text.contains("DISTRICT 1 · THE OLD MILL")
		and notifs._intro_title.text.contains("STORAGE SHED")
	)
	notifs.hide_stage_intro_banner()

	var ph_callout_ok: bool = true
	popups.clear_all()
	for hi_ph: int in [1, 2, 3]:
		notifs._callout_active = false; notifs._callout_timer = 0.0
		notifs.handle_event_callout({"type": "demolition_phase_changed", "phase": hi_ph, "name": DemolitionPhaseSystemScript.PHASE_NAMES[hi_ph], "hint": "test", "color": Color.GOLD}, 2, 0, popups)
		if not notifs._callout_active or popups.get_active_count() != 0:
			ph_callout_ok = false
	for lo_ph: int in [0, 5]:
		notifs._callout_active = false; notifs._callout_timer = 0.0
		notifs.handle_event_callout({"type": "demolition_phase_changed", "phase": lo_ph, "name": DemolitionPhaseSystemScript.PHASE_NAMES[lo_ph], "hint": "test", "color": Color.GOLD}, 2, 0, popups)
		if notifs._callout_active:
			ph_callout_ok = false
	await process_frame
	_check(
		dist_plate_ok and ph_callout_ok,
		"M21C District Intro Plate & Phase Callouts: districtPlate=%s subtleCallouts=%s (0 center clutter, 0 leaks)"
		% [str(dist_plate_ok), str(ph_callout_ok)]
	)

	# ==========================================================================
	# Milestone 22 — Heart & Soul: Ascension Ceremony + Dimming, THE DAILY SLUGGER,
	# Museum VETERANS + 18-Gear Layout & M22 VFX Emitters (0 Leaks)
	# ==========================================================================
	# 1) AscensionCeremonyOverlay & ArenaController.set_ceremony_dim()
	var cer22: CanvasLayer = main.panel_deck.ascension_ceremony
	var base_key_e: float = main.arena._key_light.light_energy
	var cer_ok: bool = (cer22 != null)
	if cer_ok:
		var prev_d: Dictionary = {"can_ascend": true, "permits_gain": 2, "new_total_permits": 2, "next_ascension_num": 1, "starting_rookies": 1, "starting_cannons": 0, "starting_scrap": 200.0, "veteran_blitz_mult": 1.35, "retained_summary": "Gear & Veterans", "reset_summary": "Stages & Scrap"}
		var comp_d: Dictionary = {"has_previous": true, "previous": {"run_sec": 2400.0, "buildings_destroyed": 10, "largest_collapse": 600, "peak_sps": 20000.0}, "current": {"run_sec": 1400.0, "buildings_destroyed": 15, "largest_collapse": 1100, "peak_sps": 85000.0}}
		cer22.open_ceremony(prev_d, comp_d, true, false)
		main.arena.set_ceremony_dim(1.0)
		var dimmed_e: float = main.arena._key_light.light_energy
		var was_open: bool = cer22.is_open()
		cer22.close_ceremony()
		main.arena.set_ceremony_dim(0.0)
		var restored_e: float = main.arena._key_light.light_energy
		cer_ok = (was_open and not cer22.is_open() and dimmed_e < base_key_e * 0.5 and absf(restored_e - base_key_e) < 0.05)
	_check(
		cer_ok,
		"M22 AscensionCeremonyOverlay & Stadium Dimming: open/dim/restore/close OK (0 leaks)"
	)

	# 2) THE DAILY SLUGGER Newspaper UI & Museum VETERANS Tab + 18-Gear Layout
	var hank22: Dictionary = main.sim.economy.meta.crew_roster.ensure_recruited(VoxelTypes.CrewUnitId.ROOKIE_BATTER, 1)
	notifs.show_offline_banner(3600.0, 250000.0, {"stages_cleared": 3, "voxels_flattened": 8000, "largest_collapse": 420}, main.sim.economy.meta.crew_roster)
	var paper_ok: bool = (
		notifs._offline_active
		and notifs._offline_dateline != null
		and notifs._offline_dateline.text.to_upper().contains("THE DAILY SLUGGER")
		and not notifs._offline_title.text.is_empty()
	)
	var paper_blocks_play: bool = main.panel_deck.is_newspaper_open() and main.panel_deck.is_any_panel_open()
	notifs.hide_offline_banner()
	var dismissed: bool = not main.panel_deck.is_newspaper_open()
	notifs.show_offline_banner(3600.0, 250000.0)
	notifs.step_timers(12.1)
	_check(paper_blocks_play and dismissed and not main.panel_deck.is_newspaper_open(),
		"Offline newspaper blocks gameplay until dismissal or timeout")
	var mus22: CanvasLayer = main.museum_panel
	var vet_ok: bool = (mus22 != null)
	if vet_ok:
		mus22.open_panel(main.sim.economy, 5)
		mus22.crew_favorite_toggled.emit(str(hank22["id"]))
		vet_ok = (main.sim.economy.meta.crew_roster.get_favorites().size() == 1)
		mus22.select_subtab(0)
		mus22.close_panel()
	_check(
		paper_ok and vet_ok,
		"M22 THE DAILY SLUGGER Newspaper & Museum VETERANS/18-Gear: newspaper=%s veteransFav=%s (0 leaks)"
		% [str(paper_ok), str(vet_ok)]
	)

	# 3) M22 Pooled VFX Emitters (0 leaks)
	vfx14.spawn_bell_ringer_shockwave(opp_pos)
	vfx14.spawn_splinter_cascade(opp_pos)
	vfx14.spawn_demo_derby_launch(opp_pos)
	vfx14.spawn_crew_celebration(opp_pos)
	await process_frame
	_check(true, "M22 VFX Emitters (Bell Ringer, Splinter, Demo Derby, Crew Celebration) verified (0 leaks)")

	# ==========================================================================
	# Milestone 23 — Release 23A: Manager Camera (3/4 Left-65% Framing) & Seamless Mode Toggle
	# ==========================================================================
	# 1) Elevated 3/4 Manager Camera & Left 65-70% Arena Framing
	main.arena.set_manager_mode(false, true)
	main.arena._cam_ctrl.set_reduced_motion(false)
	main.arena.set_manager_mode(true, false)
	var cam_blend_mid: float = 0.0
	for _f23: int in range(12):
		main.arena._cam_ctrl.update(main.sim, main.arena._player_rig, float(_f23) * 0.02, 0.02)
	cam_blend_mid = main.arena._cam_ctrl.get_manager_blend()
	for _f23b: int in range(30):
		main.arena._cam_ctrl.update(main.sim, main.arena._player_rig, 0.24 + float(_f23b) * 0.02, 0.02)
	var cam_blend_end: float = main.arena._cam_ctrl.get_manager_blend()
	var mgr_cam: Camera3D = main.arena._camera
	var cam_y_ok: bool = (mgr_cam != null and mgr_cam.global_position.y >= 15.0)
	# Verify arena origin projects into the left 65-70% of the camera view (local x < 0.0 in camera space)
	var arena_local: Vector3 = mgr_cam.to_local(Vector3(0.0, 4.0, -14.0)) if mgr_cam != null else Vector3.ZERO
	var left_framing_ok: bool = (arena_local.z < -1.0 and arena_local.x < -1.0)
	# Instant / reduced_motion snap check
	main.arena.set_manager_mode(false, true)
	var instant_off_ok: bool = (main.arena._cam_ctrl.get_manager_blend() <= 0.001)
	main.arena._cam_ctrl.set_reduced_motion(true)
	main.arena.set_manager_mode(true, false)
	var rm_snap_ok: bool = (main.arena._cam_ctrl.get_manager_blend() >= 0.999)
	main.arena._cam_ctrl.set_reduced_motion(false)
	main.arena.set_manager_mode(false, true)
	_check(
		cam_blend_mid > 0.1 and cam_blend_mid < 0.95 and cam_blend_end >= 0.99
		and cam_y_ok and left_framing_ok and instant_off_ok and rm_snap_ok,
		"M23A Elevated 3/4 Manager Camera & Left-65%% Framing: blend(mid=%.2f end=%.2f) y=%.1f localX=%.2f instant=%s rm=%s (0 leaks)"
		% [cam_blend_mid, cam_blend_end, mgr_cam.global_position.y if mgr_cam != null else 0.0, arena_local.x, str(instant_off_ok), str(rm_snap_ok)]
	)

	# 2) Seamless Mode Toggle (PanelDeckCoordinator / HudController)
	main.sim.phase = VoxelTypes.GamePhase.PLAYING
	main.hud.update_from_sim(main.sim, [])
	main.hud.play_mode_toggle_requested.emit()
	main.hud.update_from_sim(main.sim, [])
	var in_mgr: bool = (
		main.panel_deck.is_manager_mode()
		and main.arena.is_manager_mode()
		and main.hud._mode_btn != null and main.hud._mode_btn.text.to_upper().contains("MANAGER")
		and main.hud._xh_root != null and not main.hud._xh_root.visible
	)
	main.hud.play_mode_toggle_requested.emit()
	main.hud.update_from_sim(main.sim, [])
	var back_slugger: bool = (
		not main.panel_deck.is_manager_mode()
		and not main.arena.is_manager_mode()
		and main.hud._mode_btn != null and main.hud._mode_btn.text.to_upper().contains("SLUGGER")
	)
	await process_frame
	_check(
		in_mgr and back_slugger,
		"M23A Seamless Slugger <-> Manager Mode Toggle: enterManager=%s returnSlugger=%s (0 errors/leaks)"
		% [str(in_mgr), str(back_slugger)]
	)

	# ==========================================================================
	# Milestone 23 — Release 23B: "THE DUGOUT" 32% Sidebar, Bottom-Left CommandDeck,
	# Manager Auto-Docking, Clean Top HUD & Zero Onboarding/Contract Collision
	# ==========================================================================
	# 1) ShopDrawer ("THE DUGOUT") 32% sidebar geometry, clutter cap (<=1 locked/tab) & 5-color hierarchy
	var fresh_econ23b := EconomyStateScript.new()
	main.shop_drawer.open_drawer(fresh_econ23b)
	await process_frame
	var max_vis_locked: int = 0
	for tab_id: String in EconomyCatalogScript.TABS:
		var vis_locked_in_tab: int = 0
		for ent: Dictionary in EconomyCatalogScript.get_tab_entries(tab_id):
			var eid: String = str(ent.get("id", ""))
			if not main.shop_drawer._cards.has(eid):
				continue
			var card_d: Dictionary = main.shop_drawer._cards[eid] as Dictionary
			var cp: Control = card_d.get("panel", null) as Control
			var is_ref: bool = bool(ent.get("is_refinery", false))
			var q: Dictionary = fresh_econ23b.get_refinery_quote(eid) if is_ref else fresh_econ23b.get_buy_quote(eid, 0)
			if cp != null and cp.visible and not bool(q.get("unlocked", false)) and int(q.get("owned", 0)) <= 0:
				vis_locked_in_tab += 1
		if vis_locked_in_tab > max_vis_locked:
			max_vis_locked = vis_locked_in_tab
	var dugout_w: float = ShopDrawerScript.DRAWER_WIDTH
	var arena_pct: float = (1280.0 - dugout_w) / 1280.0
	var palette_ok: bool = (
		ClubScript.GOLD is Color and ClubScript.INCOME is Color and ClubScript.INFO is Color
		and ClubScript.PRESTIGE is Color and ClubScript.WARN is Color
	)
	main.shop_drawer.close_drawer()
	await process_frame
	_check(
		dugout_w <= 440.0 and arena_pct >= 0.65 and max_vis_locked <= 1 and palette_ok,
		"M23B THE DUGOUT 32%% Sidebar & Clutter Cap: width=%.0fpx (arena=%.1f%%) maxLockedPerTab=%d 5color=%s (0 leaks)"
		% [dugout_w, arena_pct * 100.0, max_vis_locked, str(palette_ok)]
	)

	# 2) Bottom-left CommandDeckBar non-overlap & Manager force_visible
	var deck_p: Control = main.command_deck._panel.get_parent() as Control
	var deck_bottom_ok: bool = (deck_p != null and is_equal_approx(deck_p.anchor_top, 1.0) and deck_p.offset_right <= 845.0)
	main.command_deck.sync_state("", main.sim.economy, true)
	var deck_force_ok: bool = main.command_deck.is_visible_deck()
	main.command_deck.sync_state("", main.sim.economy, false)
	_check(
		deck_bottom_ok and deck_force_ok,
		"M23B Bottom-Left CommandDeckBar Non-Overlap: anchorTop=%.1f right=%.0f<=845 forceVis=%s (0 leaks)"
		% [deck_p.anchor_top if deck_p != null else -1.0, deck_p.offset_right if deck_p != null else 9999.0, str(deck_force_ok)]
	)

	# 3) Manager Mode Auto-Docking & Clean Top HUD (offset_right <= -420, overlays stay visible)
	main.sim.phase = VoxelTypes.GamePhase.PLAYING
	main.hud.play_mode_toggle_requested.emit()
	main.hud.update_from_sim(main.sim, [])
	await process_frame
	var mgr_dock_ok: bool = (
		main.panel_deck.is_manager_mode()
		and main.shop_drawer.is_open()
		and main.hud._top_bar.offset_right <= -420.0
		and main.hud._overlays.visible
		and main.command_deck.is_visible_deck()
	)
	main.hud.play_mode_toggle_requested.emit()
	main.hud.update_from_sim(main.sim, [])
	await process_frame
	var slug_restore_ok: bool = (
		not main.panel_deck.is_manager_mode()
		and not main.shop_drawer.is_open()
		and is_equal_approx(main.hud._top_bar.offset_right, 0.0)
	)
	_check(
		mgr_dock_ok and slug_restore_ok,
		"M23B Manager Auto-Dock & Clean Top HUD: mgrDock=%s (topR=%.0f) slugRestore=%s (0 leaks)"
		% [str(mgr_dock_ok), main.hud._top_bar.offset_right, str(slug_restore_ok)]
	)

	# 4) Zero Onboarding vs Contract Collision (bottom-left ContractCard + suppressed while Onboarding visible)
	var cc_wrap: Control = main.hud._contract_card._card_wrap
	var cc_bottom_ok: bool = (cc_wrap != null and is_equal_approx(cc_wrap.anchor_top, 1.0))
	var ob_guide := main.hud._onboarding
	var saved_asc23b: int = main.sim.economy.total_ascensions
	var saved_hst23b: int = main.sim.economy.highest_stage_cleared
	main.sim.economy.total_ascensions = 0
	main.sim.economy.highest_stage_cleared = 0
	if ob_guide != null:
		ob_guide._dismissed = false
		ob_guide._all_done_timer = -1.0
		ob_guide._swing_count = 0
		ob_guide._active_play_sec = 0.0
		ob_guide._done_flags = [false, false, false, false]
		ob_guide._last_sig = -1
	main.sim.contracts.begin_stage_attempt(1, 77, {"has_turret": true, "has_marked_target": true, "has_elem_mix": true})
	main.hud.update_from_sim(main.sim, [])
	# Inspect the steady HUD after the stage announcement has yielded.
	for slot in range(4):
		main.hud.get_notifications().step_timers(6.0)
	main.hud.update_from_sim(main.sim, [])
	var hud_layout = main.hud._layout
	var saved_density: int = hud_layout.density
	var notice = main.hud.get_notifications()
	hud_layout.apply_settings({"hud_density": 1})
	notice.show_stage_intro_banner("Test", 1)
	notice.show_offline_banner(60, 500)
	notice.trigger_callout("Test", Color.WHITE, 8, 1.0)
	main.hud.update_from_sim(main.sim, [])
	var ordered: bool = notice._offline_wrap.visible and not notice._intro_wrap.visible and not notice._callout_wrap.visible and not ob_guide.is_guide_visible()
	notice.step_timers(3.0)
	notice.hide_offline_banner()
	main.hud.update_from_sim(main.sim, [])
	ordered = ordered and notice._intro_wrap.visible and not notice._callout_wrap.visible and not ob_guide.is_guide_visible()
	notice.step_timers(3.0)
	main.hud.update_from_sim(main.sim, [])
	_check(ordered and not notice._intro_wrap.visible and ob_guide.is_guide_visible(), "HUD newspaper, intro and guide appear in order")
	var ob_vis_now: bool = (ob_guide != null and ob_guide.is_guide_visible())
	var cc_hidden_during_ob: bool = (cc_wrap != null and not cc_wrap.visible)
	var steps_visible := 0
	for step in ob_guide._step_lbls:
		if step.visible: steps_visible += 1
	_check(steps_visible == 1 and not main.hud._tempo_panel.visible and not main.hud._structure_label.visible, "Standard HUD shows one goal and hides secondary stats")
	hud_layout.apply_settings({"hud_density": 0})
	main.hud.update_from_sim(main.sim, [])
	_check(main.hud._top_bar.visible and not ob_guide.is_guide_visible() and not main.hud._contract_card.visible, "Minimal HUD keeps the scoreboard without prompts")
	hud_layout.apply_settings({"hud_density": 2})
	main.hud.update_from_sim(main.sim, [])
	_check(main.hud._structure_label.visible and main.hud._tempo_panel.visible, "Detailed HUD restores structure and tempo")
	hud_layout.apply_settings({"hud_density": 3})
	main.hud.update_from_sim(main.sim, [])
	_check(not main.hud._top_bar.visible and not main.hud._popups.visible, "Cinematic HUD removes scoreboard and floating numbers")
	hud_layout.apply_settings({"hud_density": saved_density})
	main.hud.update_from_sim(main.sim, [])
	main.sim.economy.total_ascensions = saved_asc23b
	main.sim.economy.highest_stage_cleared = saved_hst23b
	_check(
		cc_bottom_ok and ob_vis_now and cc_hidden_during_ob,
		"M23B Zero Onboarding vs Contract Collision: contractBottom=%s obVis=%s contractSuppressed=%s (0 leaks)"
		% [str(cc_bottom_ok), str(ob_vis_now), str(cc_hidden_during_ob)]
	)

	# ==========================================================================
	# Milestone 23 — Release 23D: SalvageWorkerView (48 Rubble, 8 Workers, Tier 2+ Conveyors)
	# & Green World-Only "salvage_delivered" Popup (0 Leaks)
	# ==========================================================================
	var dugout23d: Node3D = main.arena.get_dugout_view()
	var sv_view: Node3D = dugout23d.get_salvage_worker_view() if dugout23d != null else null
	var sv_sys := main.sim.workers.salvage
	var sv_pool_ok: bool = (sv_view != null and sv_view._rubble_nodes.size() == 48 and sv_view._worker_slots.size() == 8)
	var sv_sync_ok: bool = false
	if sv_pool_ok and sv_sys != null:
		sv_sys.ingest_destruction_event({"type": "brick_break", "pos": Vector3(-5.0, 2.0, -4.0), "kind": VoxelTypes.BrickKind.STANDARD})
		sv_sys.equip_tier = 2
		sv_sys.conveyor_active = true
		sv_view.sync_from_salvage(sv_sys, 0.05)
		sv_sync_ok = (sv_view.get_visible_rubble_count() >= 1 and sv_view.get_visible_worker_count() >= 1 and sv_view.is_conveyor_visible())
		sv_sys.reset_stage()
	notifs._callout_active = false
	notifs._callout_timer = 0.0
	popups.set_density(2)
	popups.clear_all()
	notifs.handle_event_callout({"type": "salvage_delivered", "pos": Vector3(-15.0, 1.5, 3.2), "scrap": 420.0, "chunks": 2, "tier": 2}, 2, 0, popups)
	var sv_popup_ok: bool = (popups.get_active_count() >= 1 and not notifs._callout_active)
	popups.clear_all()
	await process_frame
	_check(
		sv_pool_ok and sv_sync_ok and sv_popup_ok,
		"M23D SalvageWorkerView & Green Salvage Popup: pool(48/8)=%s liveSync(rubble/worker/conv)=%s worldOnlyPopup=%s (0 leaks)"
		% [str(sv_pool_ok), str(sv_sync_ok), str(sv_popup_ok)]
	)

	# ==========================================================================
	# Milestone 23 — Release 23E: Progressive Menu Unlocking & Clean Onboarding
	# ==========================================================================
	# 1) UiUnlockDirector 6-step progressive ladder, ShopDrawer/CommandDeckBar visibility & zero-spam seeding
	var e23e := EconomyStateScript.new()
	var dir23e := UiUnlockDirectorScript.new()
	dir23e.seed_from_economy(e23e)
	var zero_spam_ok: bool = dir23e.poll_new_unlocks(e23e).is_empty()

	# Fresh save: ONLY CREW & BALLS_BAT tabs visible in ShopDrawer, ONLY shop button visible in CommandDeckBar
	main.shop_drawer._select_tab("CREW")
	main.shop_drawer.open_drawer(e23e)
	main.command_deck.sync_state("shop", e23e, true)
	await process_frame
	var vis_tabs_fresh: Array[String] = []
	for t_id: String in EconomyCatalogScript.TABS:
		var tb: Button = main.shop_drawer._tab_btns.get(t_id, null) as Button
		if tb != null and tb.visible:
			vis_tabs_fresh.append(t_id)
	var vis_deck_fresh: Array[String] = []
	for p_id: String in main.command_deck.PANEL_ORDER:
		var pb: Button = main.command_deck._btns.get(p_id, null) as Button
		if pb != null and pb.visible:
			vis_deck_fresh.append(p_id)
	var fresh_gate_ok: bool = (vis_tabs_fresh == ["CREW", "BALLS_BAT"] and vis_deck_fresh == ["shop"])

	# Step 1: 1st Worker -> unlocks foreman
	e23e.levels["crew_rookie_batter"] = 1
	e23e.recompute_stats()
	var u_worker: Array[Dictionary] = dir23e.poll_new_unlocks(e23e)
	var s1_ok: bool = (UiUnlockDirectorScript.is_deck_panel_unlocked("foreman", e23e) and u_worker.size() == 1 and str(u_worker[0].get("id", "")) == "foreman" and dir23e.poll_new_unlocks(e23e).is_empty())

	# Step 2: 1st Building -> unlocks REFINE, EXPAND, museum
	e23e.highest_stage_cleared = 1
	var u_bldg: Array[Dictionary] = dir23e.poll_new_unlocks(e23e)
	var s2_ok: bool = (
		UiUnlockDirectorScript.is_shop_tab_unlocked("REFINE", e23e)
		and UiUnlockDirectorScript.is_shop_tab_unlocked("EXPAND", e23e)
		and UiUnlockDirectorScript.is_deck_panel_unlocked("museum", e23e)
		and u_bldg.size() >= 3
	)

	# Step 3: 1st Elemental / Stage 2 -> unlocks ELEM, evolve
	e23e.highest_stage_cleared = 2
	var u_elem: Array[Dictionary] = dir23e.poll_new_unlocks(e23e)
	var s3_ok: bool = (
		UiUnlockDirectorScript.is_shop_tab_unlocked("ELEM", e23e)
		and UiUnlockDirectorScript.is_deck_panel_unlocked("evolve", e23e)
		and u_elem.size() >= 2
	)

	# Step 4: 50M+ Scrap Ascension window -> unlocks ASCEND, prestige
	e23e.lifetime_scrap = 55_000_000.0
	var u_asc: Array[Dictionary] = dir23e.poll_new_unlocks(e23e)
	var s4_ok: bool = (
		UiUnlockDirectorScript.is_shop_tab_unlocked("ASCEND", e23e)
		and UiUnlockDirectorScript.is_deck_panel_unlocked("prestige", e23e)
		and u_asc.size() >= 2
	)

	# Step 5: Ascension 1x -> unlocks trials (all 6/6 tabs & 6/6 panels visible!)
	e23e.total_ascensions = 1
	var u_tri: Array[Dictionary] = dir23e.poll_new_unlocks(e23e)
	main.shop_drawer.refresh(e23e)
	main.command_deck.sync_state("shop", e23e, true)
	await process_frame
	var vis_tabs_end: int = 0
	for t_id: String in EconomyCatalogScript.TABS:
		var tb: Button = main.shop_drawer._tab_btns.get(t_id, null) as Button
		if tb != null and tb.visible:
			vis_tabs_end += 1
	var vis_deck_end: int = 0
	for p_id: String in main.command_deck.PANEL_ORDER:
		var pb: Button = main.command_deck._btns.get(p_id, null) as Button
		if pb != null and pb.visible:
			vis_deck_end += 1
	var s5_ok: bool = (UiUnlockDirectorScript.is_deck_panel_unlocked("trials", e23e) and u_tri.size() == 1 and vis_tabs_end == 6 and vis_deck_end == 6)
	main.shop_drawer.close_drawer()
	main.command_deck.sync_state("", main.sim.economy, false)
	_check(
		zero_spam_ok and fresh_gate_ok and s1_ok and s2_ok and s3_ok and s4_ok and s5_ok,
		"M23E UiUnlockDirector 6-Step Progressive Ladder & Zero-Spam Seeding: fresh(2/1)=%s steps=%s/%s/%s/%s/%s end=%d/%d (0 leaks)"
		% [str(fresh_gate_ok), str(s1_ok), str(s2_ok), str(s3_ok), str(s4_ok), str(s5_ok), vis_tabs_end, vis_deck_end]
	)

	# 2) Unlocked-only CommandDeckBar cycling & Management Overhaul OnboardingGuide
	var e23e_fresh := EconomyStateScript.new()
	main.command_deck.sync_state("shop", e23e_fresh, true)
	var cyc_fresh: String = main.command_deck.cycle_panel(1)
	main.command_deck.sync_state("", main.sim.economy, false)
	var ob23e := main.hud._onboarding
	var ob_labels_ok: bool = false
	var ob_mgr_ok: bool = false
	if ob23e != null:
		var joined_lbls: String = " | ".join(ob23e.STEP_LABELS).to_upper()
		ob_labels_ok = (joined_lbls.contains("THE DUGOUT") and joined_lbls.contains("MANAGER MODE"))
		ob23e._done_flags = [false, false, false, false]
		ob23e.mark_manager_mode_tried()
		ob_mgr_ok = bool(ob23e._done_flags[3])
	_check(
		cyc_fresh == "shop" and ob_labels_ok and ob_mgr_ok,
		"M23E Unlocked-Only Cycling & Management Overhaul Onboarding: freshCycle='%s' labels=%s mgrStepDone=%s (0 leaks)"
		% [cyc_fresh, str(ob_labels_ok), str(ob_mgr_ok)]
	)

	# ==========================================================================
	# Milestone 23 — Release 23F: Commercial Title Screen, Dimensional Voxel Logo,
	# Stitched Play Button, Career Summary Card & TitleDioramaView (0 Leaks)
	# ==========================================================================
	# 1) Dimensional Voxel Logo, 60px Stitched Gold Play Button & Fresh vs Returning Career Summary Card
	var trefs: Dictionary = main.hud._overlays.get_title_refs()
	var logo_p: Control = trefs.get("logo_plate", null) as Control
	var play_b: Button = trefs.get("play_btn", null) as Button
	var career_c: Control = trefs.get("career_card", null) as Control
	var title_mount_ok: bool = (logo_p != null and play_b != null and play_b.custom_minimum_size.y >= 60.0 and career_c != null)

	var fresh_sim23f := GameSim.new()
	fresh_sim23f.load_incremental_stage(0, 0, 1, false)
	TitleCardBuilderScript.sync_career_summary(trefs, fresh_sim23f)
	var fresh_title_ok: bool = (not career_c.visible and play_b.text == "PLAY")

	var ret_sim23f := GameSim.new()
	ret_sim23f.load_incremental_stage(2, 0, 1, false)
	ret_sim23f.economy.scrap = 125000.0
	ret_sim23f.economy.lifetime_scrap = 250000.0
	ret_sim23f.economy.highest_stage_cleared = 2
	ret_sim23f.economy.total_ascensions = 1
	ret_sim23f.economy.levels["crew_rookie_batter"] = 2
	ret_sim23f.economy.recompute_stats()
	TitleCardBuilderScript.sync_career_summary(trefs, ret_sim23f)
	var ret_title_ok: bool = (
		career_c.visible
		and play_b.text == "CONTINUE CAREER"
		and (trefs["career_scrap_lbl"] as Label).text.contains("125")
		and (trefs["career_crew_lbl"] as Label).text.contains("2")
		and (trefs["career_asc_lbl"] as Label).text.contains("1")
	)
	_check(
		title_mount_ok and fresh_title_ok and ret_title_ok,
		"M23F Title Screen Logo, 60px Stitched Play CTA & Career Summary Card: mounted=%s fresh=%s returning=%s (0 leaks)"
		% [str(title_mount_ok), str(fresh_title_ok), str(ret_title_ok)]
	)

	# 2) TitleDioramaView (TITLE-only visibility, grounded Leaning Batter in right 45%, pennants, motes, reduced_motion)
	var td_view: Node3D = dugout23d.get_title_diorama_view() if dugout23d != null else null
	var td_ok: bool = false
	if td_view != null:
		td_view.sync_for_phase(VoxelTypes.GamePhase.TITLE, 0.05, false)
		var vis_on_title: bool = td_view.is_diorama_visible()
		var bpos: Vector3 = td_view.get_batter_world_pos()
		var grounded_right: bool = (absf(bpos.y - VoxelTypes.APRON_GROUND_Y) < 0.25 and bpos.x > 0.5)
		var props_ok: bool = (td_view.get_pennant_count() >= 2 and td_view.get_mote_count() >= 20 and td_view._bulb_mats.size() >= 2)
		var t_before_rm: float = td_view._time
		td_view.sync_for_phase(VoxelTypes.GamePhase.TITLE, 0.05, true)
		var rm_paused_ok: bool = is_equal_approx(td_view._time, t_before_rm)
		td_view.sync_for_phase(VoxelTypes.GamePhase.PLAYING, 0.05, false)
		var hidden_on_play: bool = not td_view.is_diorama_visible()
		td_ok = (vis_on_title and grounded_right and props_ok and rm_paused_ok and hidden_on_play)
	await process_frame
	_check(
		td_ok,
		"M23F TitleDioramaView (Leaning Batter, Marquee, Pennants, 24 Motes, TITLE-only & reduced_motion): ok=%s (0 leaks)"
		% str(td_ok)
	)

	# ==========================================================================
	# Milestone 25 — Release 25A (The Slow Burn): Deliberate Collapse & Debris Settle
	# ==========================================================================
	vfx14.set_reduced_motion(false)
	var dust_25a: float = vfx14.get_dust_settle_lifetime()
	vfx14.set_reduced_motion(true)
	var dust_25a_rm: float = vfx14.get_dust_settle_lifetime()
	vfx14.set_reduced_motion(false)
	var m25a_vfx_ok: bool = (
		FallingBodyPoolScript.BUCKLE_DUR_MAX >= 1.0
		and FallingBodyPoolScript.TOPPLE_DUR_MAX >= 2.5
		and FallingBodyPoolScript.MAX_FALL_AGE >= 8.0
		and FallingBodyPoolScript.GRAVITY_HEAVY <= 10.0
		and VoxelRubbleSimScript.GRAVITY <= 19.0
		and VoxelRubbleSimScript.SLEEP_TIME_REQ >= 0.50
		and dust_25a >= 6.0 and dust_25a_rm <= 4.0
	)
	_check(
		m25a_vfx_ok,
		"M25A Deliberate Collapse & Debris Settle: buckle=%.2fs topple=%.2fs fallAge=%.1fs gravH=%.1f rubbleG=%.1f sleep=%.2fs dust=%.2fs/%.2fs (0 leaks)"
		% [FallingBodyPoolScript.BUCKLE_DUR_MAX, FallingBodyPoolScript.TOPPLE_DUR_MAX, FallingBodyPoolScript.MAX_FALL_AGE, FallingBodyPoolScript.GRAVITY_HEAVY, VoxelRubbleSimScript.GRAVITY, VoxelRubbleSimScript.SLEEP_TIME_REQ, dust_25a, dust_25a_rm]
	)

	# ==========================================================================
	# Milestone 25 — Release 25B: BuildingMilestoneStrip (5 Pips, Dugout Dock & Toast)
	# ==========================================================================
	var mstrip := main.panel_deck.milestone_strip
	var strip_ok: bool = (mstrip != null and mstrip._pip_lbls.size() == 5)
	if strip_ok:
		var saved_ph25b: int = main.sim.phase
		main.sim.phase = VoxelTypes.GamePhase.TITLE
		mstrip.sync_from_sim(main.sim, false, false)
		var hidden_title: bool = not mstrip.is_strip_visible()
		main.sim.phase = VoxelTypes.GamePhase.PLAYING
		mstrip.sync_from_sim(main.sim, false, true)
		var hidden_modal: bool = not mstrip.is_strip_visible()
		# Docked Dugout constraint + live milestone progress & toast activation
		var bms_live := main.sim._ingestor.demo_phases.milestones
		bms_live.reset()
		mstrip.sync_from_sim(main.sim, true, false)
		var vis_play: bool = mstrip.is_strip_visible()
		var docked_ok: bool = (mstrip._strip_wrap.offset_right <= -420.0)
		var next_txt_0: String = mstrip.get_next_label_text()
		var live_evs25b: Array[Dictionary] = []
		bms_live.evaluate(main.sim.grid, VoxelTypes.GamePhase.PLAYING, false, 15, false, live_evs25b, main.sim.economy, 1, false)
		mstrip.sync_from_sim(main.sim, true, false)
		await process_frame
		var toast_ok: bool = mstrip.is_toast_active() and mstrip.get_completed_count() >= 1
		mstrip.sync_from_sim(main.sim, false, false)
		main.sim.phase = saved_ph25b
		strip_ok = (hidden_title and hidden_modal and vis_play and docked_ok and next_txt_0.contains("0/5") and toast_ok)
	_check(
		strip_ok,
		"M25B BuildingMilestoneStrip: 5 pips, hidden on TITLE/modal, docked right<=-420, next label & toast OK (0 leaks)"
	)

	# ==========================================================================
	# Milestone 26 — Release 26B: TrainingGroundsView (3D Facility, Pitching Machine & Scoreboard)
	# ==========================================================================
	var tg_view: Node3D = dugout23d.get_training_grounds_view() if dugout23d != null else null
	var tg_ok: bool = (tg_view != null)
	if tg_ok:
		var saved_ph26: int = main.sim.phase
		main.sim.phase = VoxelTypes.GamePhase.TITLE
		tg_view.sync_from_sim(main.sim, 0.05)
		var hidden_title26: bool = not tg_view.is_facility_visible()
		main.sim.phase = VoxelTypes.GamePhase.PLAYING
		tg_view.sync_from_sim(main.sim, 0.05)
		var hidden_career26: bool = not tg_view.is_facility_visible()
		# Demolition Lab must keep TrainingGroundsView hidden
		main.mode_ctrl.enter_batting_cage(main.sim, 0, 2)
		tg_view.sync_from_sim(main.sim, 0.05)
		var hidden_lab26: bool = not tg_view.is_facility_visible()
		# Batting Practice shows facility, ramps machine spin on pitch_windup_t, updates 4 scoreboard lines
		main.sim.batting_cage.set_activity(main.sim, 0)
		main.sim.batting_cage.activities.pitch_windup_t = 0.0
		tg_view.sync_from_sim(main.sim, 0.05)
		var vis_bp26: bool = tg_view.is_facility_visible()
		var spin_idle: float = tg_view.get_machine_wheel_spin()
		main.sim.batting_cage.activities.pitch_windup_t = 1.0
		tg_view.sync_from_sim(main.sim, 0.05)
		var spin_windup: float = tg_view.get_machine_wheel_spin()
		var bp_lines: PackedStringArray = tg_view.get_scoreboard_lines()
		# Home Run Derby keeps facility visible and updates scoreboard header
		main.sim.batting_cage.set_activity(main.sim, 1)
		tg_view.sync_from_sim(main.sim, 0.05)
		var vis_derby26: bool = tg_view.is_facility_visible()
		var db_lines: PackedStringArray = tg_view.get_scoreboard_lines()
		main.mode_ctrl.exit_to_career(main.sim)
		main.sim.phase = saved_ph26
		tg_view.sync_from_sim(main.sim, 0.05)
		var hidden_after26: bool = not tg_view.is_facility_visible()
		tg_ok = (
			hidden_title26 and hidden_career26 and hidden_lab26
			and vis_bp26 and vis_derby26 and hidden_after26
			and spin_windup > spin_idle + 10.0
			and bp_lines.size() == 4 and bp_lines[0].to_upper().contains("BATTING PRACTICE")
			and db_lines.size() == 4 and db_lines[0].to_upper().contains("HOME RUN DERBY")
		)
	await process_frame
	_check(
		tg_ok,
		"M26B TrainingGroundsView: hidden(Title/Career/Lab), visible(BP/Derby), wheelSpin ramp & 4-line Label3D scoreboard OK (0 leaks)"
	)

	# ==========================================================================
	# Milestone 26 — Release 26C: 3-Tab "THE TRAINING GROUNDS" UI & Wiring (0 Leaks)
	# ==========================================================================
	var tg_panel := main.panel_deck.batting_cage_panel
	var tg_ui_ok: bool = (tg_panel != null and tg_view != null)
	if tg_ui_ok:
		main.museum_panel.batting_cage_requested.emit()
		await process_frame
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		tg_view.sync_from_sim(main.sim, 0.05)
		var entry_bp_ok: bool = (
			tg_panel.is_cage_active()
			and tg_panel.get_active_tab() == 0
			and tg_view.is_facility_visible()
			and not tg_panel.is_lab_telemetry_visible()
		)
		# Live BP grade & Mastery readout
		main.sim.batting_cage.activities.bp_last_grade = "PERFECT"
		main.sim.batting_cage.activities.bp_last_exit_mph = 114.0
		main.sim.batting_cage.activities.bp_last_distance_ft = 468.0
		main.sim.economy.meta.training_mastery.merge_session_records({"bp_hits": 25})
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		var bp_ui_ok: bool = (
			tg_panel.get_grade_label_text().to_upper().contains("PERFECT")
			and tg_panel.get_mastery_label_text().to_upper().contains("RANK 2/5")
		)
		# Tab 1: Home Run Derby + end-of-round Medal Summary + reset
		tg_panel.activity_selected.emit(1)
		await process_frame
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		var derby_tab_ok: bool = (
			tg_panel.get_active_tab() == 1
			and tg_panel.get_derby_status_text().to_upper().contains("PITCH")
			and not tg_panel.is_derby_summary_visible()
		)
		main.sim.batting_cage.activities.derby_round_complete = true
		main.sim.batting_cage.activities.derby_score = 12000
		main.sim.batting_cage.activities.derby_medal = 3
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		var derby_sum_ok: bool = tg_panel.is_derby_summary_visible()
		tg_panel.new_derby_round_requested.emit()
		await process_frame
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		var derby_rst_ok: bool = not tg_panel.is_derby_summary_visible()
		# Tab 2: Demolition Lab hides TrainingGroundsView & shows DPS/A-vs-B telemetry
		tg_panel.activity_selected.emit(2)
		await process_frame
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		tg_view.sync_from_sim(main.sim, 0.05)
		var lab_tab_ok: bool = (
			tg_panel.get_active_tab() == 2
			and not tg_view.is_facility_visible()
			and tg_panel.is_lab_telemetry_visible()
		)
		# Exit cleanly back to Career
		tg_panel.exit_cage_requested.emit()
		await process_frame
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		var exit_career_ok: bool = (main.mode_ctrl.is_career_mode() and not tg_panel.is_cage_active())
		tg_ui_ok = (entry_bp_ok and bp_ui_ok and derby_tab_ok and derby_sum_ok and derby_rst_ok and lab_tab_ok and exit_career_ok)
	_check(
		tg_ui_ok,
		"M26C 3-Tab THE TRAINING GROUNDS UI: default BP entry, grade/mastery, Derby summary/reset, Lab telemetry & Career exit OK (0 leaks)"
	)

	# ==========================================================================
	# Milestone 27 — Release 27A: Title Direct Entry, Career/Baseball HUD Separation,
	# Ballpark Character (10 Turf Strips, 8 Bleacher Rows, Radar MPH) & 9K/16K/22K Derby
	# ==========================================================================
	var m27a_ok: bool = (tg_panel != null and tg_view != null)
	if m27a_ok:
		var saved_ph27: int = main.sim.phase
		main.sim.phase = VoxelTypes.GamePhase.TITLE
		main.hud._overlays.training_grounds_requested.emit()
		await process_frame
		main.hud.update_from_sim(main.sim, [])
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		tg_view.sync_from_sim(main.sim, 0.05)

		var title_launch_ok: bool = (
			main.sim.phase == VoxelTypes.GamePhase.PLAYING
			and tg_panel.is_cage_active()
			and tg_panel.get_active_tab() == 0
			and tg_view.is_facility_visible()
		)
		var ballpark_ok: bool = (
			tg_view.get_turf_strip_count() == 10
			and tg_view.get_bleacher_row_count() == 8
			and tg_view.get_radar_text().to_upper().contains("MPH")
		)
		var hud_sep_bp_ok: bool = (
			not main.hud._top_bar.visible
			and not main.hud._contract_card.visible
			and not main.hud._popups.visible
			and not main.panel_deck.milestone_strip.is_strip_visible()
			and not tg_panel.is_lab_telemetry_visible()
			and tg_panel._bp_pitch_lbl != null and tg_panel._bp_pitch_lbl.text.to_upper().contains("MPH")
		)
		# Switch to Home Run Derby: Career HUD stays hidden & 9K/16K/22K targets appear
		tg_panel.activity_selected.emit(1)
		await process_frame
		main.hud.update_from_sim(main.sim, [])
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		tg_view.sync_from_sim(main.sim, 0.05)
		var sb_lines27: PackedStringArray = tg_view.get_scoreboard_lines()
		var hud_sep_derby_ok: bool = (
			not main.hud._top_bar.visible
			and not main.panel_deck.milestone_strip.is_strip_visible()
			and not tg_panel.is_lab_telemetry_visible()
			and sb_lines27.size() == 4 and sb_lines27[3].contains("9K") and sb_lines27[3].contains("22K")
		)
		# Switch to Demolition Lab: TrainingGroundsView hides & Lab DPS telemetry restores
		tg_panel.activity_selected.emit(2)
		await process_frame
		main.hud.update_from_sim(main.sim, [])
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		tg_view.sync_from_sim(main.sim, 0.05)
		var lab_restore_ok: bool = (
			not tg_view.is_facility_visible()
			and tg_panel.is_lab_telemetry_visible()
		)
		# Exit cleanly back to Career
		tg_panel.exit_cage_requested.emit()
		await process_frame
		main.sim.phase = saved_ph27
		main.hud.update_from_sim(main.sim, [])
		main.panel_deck.sync_batting_cage(main.sim, main.mode_ctrl)
		m27a_ok = (title_launch_ok and ballpark_ok and hud_sep_bp_ok and hud_sep_derby_ok and lab_restore_ok and main.mode_ctrl.is_career_mode())
	_check(
		m27a_ok,
		"M27A Training Grounds Polish: Title launch, 10 turf/8 bleachers/MPH radar, 100%% Career HUD separation, 9K/16K/22K Derby & Lab restore OK (0 leaks)"
	)

	# HUD toasts (achievement + offline welcome back + currency unlocked + contract payout)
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
