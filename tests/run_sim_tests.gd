extends SceneTree

## Consolidated 5-Currency Incremental Demolition + Rust VoxelKernel 0.3.0 Simulation Test Suite
## Uses BalanceConfig as single source of truth (zero hardcoded drifted dimensions/thresholds).
## Covers:
## - BigNum formatting & O(1) geometric cost_of_n / max_affordable
## - EconomyCatalog (59 entries / 6 tabs), EconomyState, CurrencyLedger (5 currencies + unlock events)
## - Permit int64 overflow clamping (1e30/1e120/INF/NAN) + logarithmic >100 permit softcap
## - exp_auto_advance (Turbo Advance), syn_superconduct_grid, exp_plot_tier_1/2/3 non-bypass
## - SaveManager v2 SHA-256 envelope + offline progress + clock-skew guard (isolated save path)
## - IconFactory (all 47 procedural 32x32 icons) & all split modules (BalanceConfig, VoxelDestruction,
##   StagesEarly, StagesLate, AudioSynthBank, ArenaCamera, BallSwarmView, HudOverlays)
## - Rust VoxelKernel 0.3.0 dynamic Tier 0..3 (64x48x80..96x64x128), 50-ball batch (0% overhead),
##   Split-Gates + >50 Overcharge, spatial crater & 80ms collapse coalescing
## - WorkerSim (10 crew + PLAYER_RESERVED + dive-save), Charge Swings, Bunt 0.65x, Golden Piñata, Zero Game Over
## - Anti-tunneling (120 vox/s + forecourt-outside-grid fat-ray DDA), ghost-edge, crater step-up + airborne no-snap
## - Elements + 3 Reactions, Tactical Bricks, Monumental Incremental Stages 0..8 + .vox
## - 50-Ball Storm Peak Benchmark on Tier 3 Megaplot (96x64x128, 192 Chunks)

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const CurrencyLedgerScript := preload("res://scripts/incremental/currency_ledger.gd")
const UpgradePreviewScript := preload("res://scripts/incremental/upgrade_preview.gd")
const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const SaveManagerScript := preload("res://scripts/incremental/save_manager.gd")
const WorkerSimScript := preload("res://scripts/incremental/worker_sim.gd")
const ElementalResolverScript := preload("res://scripts/sim/elemental_resolver.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const VoxelDestructionScript := preload("res://scripts/sim/voxel_destruction.gd")
const StagesEarlyScript := preload("res://scripts/levels/stages_early.gd")
const StagesLateScript := preload("res://scripts/levels/stages_late.gd")
const VoxImporterScript := preload("res://scripts/levels/vox_importer.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const HudOverlaysScript := preload("res://scripts/ui/hud_overlays.gd")
const ArenaCameraScript := preload("res://scripts/view/arena_camera.gd")
const BallSwarmViewScript := preload("res://scripts/view/ball_swarm_view.gd")
const AudioSynthBankScript := preload("res://scripts/view/audio_synth_bank.gd")
const VoxelChunkViewScript := preload("res://scripts/view/voxel_chunk_view.gd")
const VoxelRubbleSimScript := preload("res://scripts/view/voxel_rubble_sim.gd")
const VoidWellSystemScript := preload("res://scripts/sim/void_well_system.gd")
const ProceduralStageBuilderScript := preload("res://scripts/levels/procedural_stage_builder.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const BossStageBuilderScript := preload("res://scripts/levels/boss_stage_builder.gd")
const StageModifiersScript := preload("res://scripts/sim/stage_modifiers.gd")
const PrestigeTreeScript := preload("res://scripts/incremental/prestige_tree.gd")
const EquipmentSystemScript := preload("res://scripts/incremental/equipment_system.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const MusicDirectorScript := preload("res://scripts/view/music_director.gd")
const CharacterSystemScript := preload("res://scripts/incremental/character_system.gd")
const DemoPropsSystemScript := preload("res://scripts/sim/demo_props_system.gd")
const CorridorPowerupViewScript := preload("res://scripts/view/corridor_powerup_view.gd")
const DemoPropsViewScript := preload("res://scripts/view/demo_props_view.gd")
const FallingBodyPoolScript := preload("res://scripts/view/falling_voxel_body.gd")
const BiomeAtmosphereScript := preload("res://scripts/view/biome_atmosphere.gd")
const MasteryTrialStateScript := preload("res://scripts/sim/mastery_trial_state.gd")
const GameModeControllerScript := preload("res://scripts/session/game_mode_controller.gd")
const Clubhouse3dViewScript := preload("res://scripts/view/clubhouse_3d_view.gd")
const StageEditorSessionScript := preload("res://scripts/sim/stage_editor_session.gd")
const VoxExporterScript := preload("res://scripts/levels/vox_exporter.gd")
const ReleaseConfigScript := preload("res://scripts/config/release_config.gd")
const InputRebindManagerScript := preload("res://scripts/steam/input_rebind_manager.gd")
const InputGlyphsScript := preload("res://scripts/ui/input_glyphs.gd")
const ComboMomentumSystemScript := preload("res://scripts/sim/combo_momentum_system.gd")
const GoldenOpportunitySystemScript := preload("res://scripts/sim/golden_opportunity_system.gd")
const ProjectileSynergySystemScript := preload("res://scripts/sim/projectile_synergy_system.gd")
const BattingCageStateScript := preload("res://scripts/sim/batting_cage_state.gd")
const AutoForemanScript := preload("res://scripts/incremental/auto_foreman.gd")
const ImpactResolverScript := preload("res://scripts/sim/impact_resolver.gd")
const UpgradeMilestonesScript := preload("res://scripts/incremental/upgrade_milestones.gd")
const SpeedControlSystemScript := preload("res://scripts/sim/speed_control_system.gd")
const MaterialResistanceSystemScript := preload("res://scripts/sim/material_resistance_system.gd")
const DemolitionPhaseSystemScript := preload("res://scripts/sim/demolition_phase_system.gd")
const DistrictCatalogScript := preload("res://scripts/levels/district_catalog.gd")
const CrewRosterSystemScript := preload("res://scripts/incremental/crew_roster_system.gd")
const DailySluggerGeneratorScript := preload("res://scripts/incremental/daily_slugger_generator.gd")
const EquipmentEffectSystemScript := preload("res://scripts/sim/equipment_effect_system.gd")
const ManagerModeControllerScript := preload("res://scripts/sim/manager_mode_controller.gd")
const SalvageSystemScript := preload("res://scripts/sim/salvage_system.gd")
const CareerPacingScript := preload("res://scripts/sim/career_pacing.gd")
const BuildingMilestoneSystemScript := preload("res://scripts/sim/building_milestone_system.gd")
const TrainingGroundsActivitiesScript := preload("res://scripts/sim/training_grounds_activities.gd")
const TrainingMasteryScript := preload("res://scripts/incremental/training_mastery.gd")

const DT: float = 1.0 / 120.0
const TEST_SAVE_PATH := "user://qa_sim_save_isolated.json"

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	print("=== Voxel Slugger Consolidated 5-Currency & Rust 0.3.0 Simulation Test Suite ===")
	_test_split_modules_and_icon_factory()
	_test_bignum_formatting_and_geometric_series()
	_test_economy_catalog_five_currencies_and_hardening()
	_test_save_manager_v2_envelope_and_offline_progress()
	_test_rust_kernel_030_tiers_and_palettes()
	_test_50_ball_rust_batch_split_gates_and_coalescing()
	_test_workers_charge_swing_bunt_pinata_and_zero_gameover()
	_test_incremental_stages_plot_tier_gate_and_vox_importer()
	_test_player_controller_locomotion_dash_jump_stepup_and_airborne()
	_test_3d_batting_ballistic_returns_and_1hop_rule()
	_test_live_tempo_presets_abc()
	_test_anti_tunneling_forecourt_dda_and_min_vz()
	_test_teardown_crater_hardness_soot_and_collapse()
	_test_elements_and_three_reactions()
	_test_tactical_bricks_multiball_turret_and_parry()
	_test_milestone3_backline_combo_clones_flyby_and_poison()
	_test_void_element_gravity_wells()
	_test_demolition_contracts_section6_matrix()
	_test_high_impact_teardown_destruction_suite()
	_test_milestone4_core_analytics_preview_records_and_tiers()
	_test_f1_f2_f3_f4_procedural_daily_replay_away_and_xray()
	_test_p1_5_rust_vs_gdscript_parity()
	_test_milestone5_projectile_evolution_trees()
	_test_milestone6_boss_megastructures_and_modifiers()
	_test_milestone7_prestige_tree_and_auto_foreman()
	_test_milestone8_equipment_museum_and_custom_vox()
	_test_milestone10_characters_weapons_tactical_bricks_and_corridor()
	_test_milestone11_demo_props_crushing_collapse_and_atmosphere()
	_test_milestone12_void_tree_mastery_trials_and_dps_dummy()
	_test_milestone13_stage_editor_demo_rebind_localization()
	_test_milestone14_demolition_overhaul()
	_test_milestone15_load_bearing_rotors_and_material_debris()
	_test_milestone16_finisher_stage0_pacing_and_ascension_power()
	_test_milestone17_spectacle_momentum_opportunities_and_telemetry()
	_test_milestone18_adaptive_assist_grace_and_loaner()
	_test_milestone19_projectile_synergies_and_codex()
	_test_milestone20_batting_cage_foreman_queue_and_qol()
	_test_milestone21a_weight_velocity_windows_and_collapse()
	_test_milestone21b_progression_milestones_speed_and_crew()
	_test_milestone21c_architecture_materials_phases_and_districts()
	_test_milestone22_heart_and_soul_roster_newspaper_and_legendaries()
	_test_milestone23a_manager_mode_controller()
	_test_milestone24_career()
	_test_milestone23c_siege_lifespan_and_core_protection()
	_test_milestone23d_salvage_workers_and_recovery_loop()
	_test_milestone25a_slow_burn_physics_and_cadence()
	_test_milestone25b_building_sub_milestones()
	_test_milestone25d_slow_burn_e2e_integration()
	_test_milestone26a_training_grounds_facility_and_activities()
	_test_milestone26b_training_mastery_and_weapon_integration()
	_test_milestone27a_training_grounds_polish_rebalance_and_title_entry()
	_test_milestone27b_opening_anti_snowball_and_foundry_vaults()
	_test_wave1_polish_and_architecture_hygiene()
	_test_50_ball_storm_tier3_peak_benchmark()

	print("=== Sim Test Results: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		printerr("[FAIL] %s" % label)


# ==============================================================================
# 1. Consolidated Split Modules & Procedural 32x32 IconFactory (40 Icons)
# ==============================================================================
func _test_split_modules_and_icon_factory() -> void:
	_assert(
		BalanceConfigScript != null
		and VoxelDestructionScript != null
		and StagesEarlyScript != null
		and StagesLateScript != null
		and AudioSynthBankScript != null
		and ArenaCameraScript != null
		and BallSwarmViewScript != null
		and HudOverlaysScript != null,
		"All 8 consolidated split modules preload cleanly"
	)

	var all_ids: PackedStringArray = IconFactoryScript.get_all_icon_ids()
	for icon_id: String in ["poison", "void", "echo_clone", "contract_mine", "contract_parry", "contract_thermal", "contract_target"]:
		_assert(all_ids.has(icon_id), "Workshop and contract icon registered: " + icon_id)
	_assert(all_ids.size() == 47, "IconFactory exposes all 47 procedural icons (got %d)" % all_ids.size())
	IconFactoryScript.clear_cache()
	var t0: int = Time.get_ticks_usec()
	var all_ok: bool = true
	for icon_id: String in all_ids:
		var tex: ImageTexture = IconFactoryScript.get_icon(icon_id)
		if tex == null or tex.get_width() != 32 or tex.get_height() != 32:
			all_ok = false
			break
	var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var fallback_tex: ImageTexture = IconFactoryScript.get_icon("nonexistent_icon_id_probe")
	_assert(all_ok and fallback_tex != null and fallback_tex.get_width() == 32,
		"IconFactory builds all 47 32x32 ImageTextures + safe fallback cleanly (%.2f ms)" % elapsed_ms)
	IconFactoryScript.clear_cache()


# ==============================================================================
# 2. BigNum Formatting & O(1) Geometric Series Parity
# ==============================================================================
func _test_bignum_formatting_and_geometric_series() -> void:
	_assert(BigNumScript.fmt(0.0) == "0", "BigNum.fmt(0) == '0'")
	_assert(BigNumScript.fmt(999.0) == "999", "BigNum.fmt(999) == '999'")
	_assert(BigNumScript.fmt(1500.0) == "1.50K", "BigNum.fmt(1500) == '1.50K' (got %s)" % BigNumScript.fmt(1500.0))
	_assert(BigNumScript.fmt(2.5e6) == "2.50M", "BigNum.fmt(2.5e6) == '2.50M' (got %s)" % BigNumScript.fmt(2.5e6))
	_assert(BigNumScript.fmt(3.45e9) == "3.45B", "BigNum.fmt(3.45e9) == '3.45B' (got %s)" % BigNumScript.fmt(3.45e9))
	_assert(BigNumScript.fmt(4.2e12) == "4.20T", "BigNum.fmt(4.2e12) == '4.20T' (got %s)" % BigNumScript.fmt(4.2e12))
	_assert(BigNumScript.fmt(7.8e15) == "7.80Qa", "BigNum.fmt(7.8e15) == '7.80Qa' (got %s)" % BigNumScript.fmt(7.8e15))
	_assert(BigNumScript.fmt(9.1e18) == "9.10Qi", "BigNum.fmt(9.1e18) == '9.10Qi' (got %s)" % BigNumScript.fmt(9.1e18))
	_assert(BigNumScript.fmt_rate(12500.0) == "+12.5K/s", "BigNum.fmt_rate(12500) == '+12.5K/s' (got %s)" % BigNumScript.fmt_rate(12500.0))
	_assert(BigNumScript.fmt_duration(3725.0) == "1h 02m", "BigNum.fmt_duration(3725) == '1h 02m' (got %s)" % BigNumScript.fmt_duration(3725.0))

	var base: float = 450.0
	var growth: float = 1.20
	var owned: int = 7
	var count: int = 10
	var closed_cost: float = BigNumScript.cost_of_n(base, growth, owned, count)
	var iter_cost: float = 0.0
	for k: int in range(count):
		iter_cost += base * pow(growth, float(owned + k))
	var rel_err: float = absf(closed_cost - iter_cost) / maxf(1.0, iter_cost)
	_assert(rel_err < 1e-6, "BigNum.cost_of_n O(1) matches iterative sum (err=%.8f)" % rel_err)

	var max_n: int = BigNumScript.max_affordable(base, growth, owned, closed_cost * 1.001)
	_assert(max_n == count, "BigNum.max_affordable matches exact geometric threshold (got %d, expected %d)" % [max_n, count])
	_assert(BigNumScript.max_affordable(base, 1.0, 0, 1400.0) == 3, "BigNum.max_affordable handles growth==1.0 linear cost")


# ==============================================================================
# 3. 5-Currency EconomyCatalog (59 Entries / 6 Tabs), CurrencyLedger & Hardening
# ==============================================================================
func _test_economy_catalog_five_currencies_and_hardening() -> void:
	var all_entries: Array[Dictionary] = EconomyCatalogScript.get_all_entries()
	for item_id: String in ["upg_echo_clone", "elem_poison_unlock", "elem_poison_corrosion"]:
		var expected_tab := "BALLS_BAT" if item_id == "upg_echo_clone" else "ELEM"
		_assert(EconomyCatalogScript.get_entry(item_id).get("tab", "") == expected_tab, "Workshop tab for " + item_id)
	_assert(all_entries.size() == 64, "EconomyCatalog registers all 64 5-currency entries (got %d)" % all_entries.size())
	_assert(EconomyCatalogScript.TABS.size() == 6, "EconomyCatalog exposes 6 crisp shop tabs (%d)" % EconomyCatalogScript.TABS.size())

	var crew_tab: Array[Dictionary] = EconomyCatalogScript.get_tab_entries("CREW")
	var balls_tab: Array[Dictionary] = EconomyCatalogScript.get_tab_entries("BALLS_BAT")
	var elem_tab: Array[Dictionary] = EconomyCatalogScript.get_tab_entries("ELEM")
	var exp_tab: Array[Dictionary] = EconomyCatalogScript.get_tab_entries("EXPAND")
	var ref_tab: Array[Dictionary] = EconomyCatalogScript.get_tab_entries("REFINE")
	var asc_tab: Array[Dictionary] = EconomyCatalogScript.get_tab_entries("ASCEND")
	_assert(
		crew_tab.size() == 10
		and balls_tab.size() == 14
		and elem_tab.size() == 12
		and exp_tab.size() == 6
		and ref_tab.size() == 4
		and asc_tab.size() == 18,
		"EconomyCatalog 6-tab split exact (CREW=%d, BALLS=%d, ELEM=%d, EXP=%d, REF=%d, ASC=%d)"
		% [crew_tab.size(), balls_tab.size(), elem_tab.size(), exp_tab.size(), ref_tab.size(), asc_tab.size()]
	)

	# Verify BalanceConfig parity with EconomyState constants
	_assert(
		is_equal_approx(EconomyStateScript.PERMIT_DIVISOR, BalanceConfigScript.ASCENSION_SCRAP_BASE)
		and is_equal_approx(BalanceConfigScript.ASCENSION_SCRAP_BASE, 100_000_000.0),
		"EconomyState.PERMIT_DIVISOR matches BalanceConfig.ASCENSION_SCRAP_BASE (100M)"
	)

	var econ := EconomyStateScript.new()
	_assert(not econ.has_any_affordable_upgrade(), "EconomyState: fresh state has_any_affordable_upgrade() == false")
	_assert(econ.ledger.is_unlocked("scrap") and not econ.ledger.is_unlocked("essence") and not econ.ledger.is_unlocked("relics"),
		"CurrencyLedger: scrap unlocked at start, essence & relics strictly locked")

	# Atomic multi-currency spend rejects partial balance without deducting anything
	econ.scrap = 100000.0
	_assert(not econ.ledger.can_afford({"scrap": 50000.0, "shards": 15.0}),
		"CurrencyLedger.can_afford rejects missing compound currency")
	_assert(not econ.ledger.spend({"scrap": 50000.0, "shards": 15.0}) and is_equal_approx(econ.scrap, 100000.0),
		"CurrencyLedger.spend is atomic (0 partial deduction on failed multi-currency spend)")

	# Rally Fever (1x..10x), Team Hype, and all 4 Golden Frenzies
	econ.bump_rally_fever(12.0)
	_assert(is_equal_approx(econ.rally_fever, BalanceConfigScript.RALLY_FEVER_MAX),
		"EconomyState: Rally Fever clamps at %.1fx" % BalanceConfigScript.RALLY_FEVER_MAX)
	econ.trigger_team_hype(4)
	_assert(econ.team_hype_tier == 3 and econ.team_hype_timer > 0.0,
		"EconomyState: Sweet-Spot streak 4 activates Team Hype Tier 3")

	econ.activate_frenzy(VoxelTypes.FrenzyType.DEMOLITION_FRENZY, 15.0)
	econ.activate_frenzy(VoxelTypes.FrenzyType.BALL_STORM, 15.0)
	econ.activate_frenzy(VoxelTypes.FrenzyType.CRATER_JACKPOT, 15.0)
	econ.activate_frenzy(VoxelTypes.FrenzyType.SLUGGER_FEVER, 15.0)
	_assert(
		econ.has_frenzy(VoxelTypes.FrenzyType.DEMOLITION_FRENZY)
		and econ.cached_frenzy_scrap_mult >= 20.9
		and econ.cached_frenzy_swing_mult >= 49.9
		and econ.cached_frenzy_crater_mult >= 1.8
		and econ.cached_ball_storm_bonus >= 15,
		"EconomyState: all 4 Golden Frenzies active with expected multipliers"
	)

	# Stage Clear 3x First-Clear Shards + Stage 2 Elemental Essence Unlock
	var c1: Dictionary = econ.record_stage_clear(1, 0)
	var c1_repeat: Dictionary = econ.record_stage_clear(1, 0)
	_assert(bool(c1["is_first_clear"]) and int(c1["shards_gained"]) == 3 * int(c1_repeat["shards_gained"]),
		"Stage 1 clear grants 3x First-Clear Core Shards milestone (%d vs %d)"
		% [int(c1["shards_gained"]), int(c1_repeat["shards_gained"])])

	var c2: Dictionary = econ.record_stage_clear(2, 0)
	var saw_essence_unlock: bool = false
	for uev: Dictionary in (c2.get("unlocked_events", []) as Array):
		if str(uev.get("currency", "")) == "essence":
			saw_essence_unlock = true
	_assert(saw_essence_unlock and econ.ledger.is_unlocked("essence"),
		"Clearing Stage 2 unlocks Elemental Essence and emits currency_unlocked('essence')")

	# Bulk buy x1 / x10 / MAX + exp_auto_advance (Turbo Advance) + syn_superconduct_grid + exp_plot_tier_1
	econ.scrap = 1e11
	econ.run_scrap = 1e11
	econ.lifetime_scrap = 1e11
	econ.add_core_shards(100)
	_assert(econ.has_any_affordable_upgrade(), "EconomyState: O(1) has_any_affordable_upgrade() == true")
	var b1: Dictionary = econ.try_buy("crew_rookie_batter", EconomyStateScript.BUY_MODE_ONE)
	var b10: Dictionary = econ.try_buy("crew_rookie_batter", EconomyStateScript.BUY_MODE_TEN)
	_assert(bool(b1.get("ok", false)) and bool(b10.get("ok", false)) and econ.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == 11,
		"EconomyState: x1 + x10 bulk buy yields 11 Rookie Batters")

	_assert(not econ.has_turbo_advance(), "exp_auto_advance: has_turbo_advance() false before purchase")
	var buy_turbo: Dictionary = econ.try_buy("exp_auto_advance", 1)
	_assert(bool(buy_turbo.get("ok", false)) and econ.has_turbo_advance(), "exp_auto_advance unlocks Turbo Stage Advance")

	var sc_before: float = econ.get_superconduct_grid_mult()
	var buy_sc: Dictionary = econ.try_buy("syn_superconduct_grid", 1)
	_assert(bool(buy_sc.get("ok", false)) and econ.get_superconduct_grid_mult() > sc_before + 0.19,
		"syn_superconduct_grid scales Overcharge/Lightning multiplier (+20%%/rank: %.2f -> %.2f)" % [sc_before, econ.get_superconduct_grid_mult()])

	var buy_t1: Dictionary = econ.try_buy("exp_plot_tier_1", 1)
	_assert(bool(buy_t1.get("ok", false)) and bool(buy_t1.get("plot_tier_changed", false)) and econ.plot_tier_unlocked == 1,
		"exp_plot_tier_1 compound Scrap+Shards purchase unlocks Plot Tier 1")

	# Cube-root Ascension (100M * 27 = 2.7B -> 3 permits) + BalanceConfig threshold parity
	var econ_asc := EconomyStateScript.new()
	var thresh_3: float = BalanceConfigScript.next_permit_scrap_threshold(2) # 3rd permit threshold = 2.7B
	_assert(is_equal_approx(thresh_3, 27.0 * BalanceConfigScript.ASCENSION_SCRAP_BASE),
		"BalanceConfig.next_permit_scrap_threshold(2) == 2.7B")
	econ_asc.scrap = thresh_3
	econ_asc.run_scrap = thresh_3
	econ_asc.lifetime_scrap = thresh_3
	econ_asc.add_core_shards(40)
	_assert(econ_asc.calc_pending_permits() == 3, "EconomyState: cbrt Ascension at 2.7B yields 3 Permits (got %d)" % econ_asc.calc_pending_permits())

	# int64 Permit Overflow Clamping (1e30, 1e120, INF, NAN)
	var econ_ov := EconomyStateScript.new()
	econ_ov.lifetime_scrap = 1e30
	econ_ov.run_scrap = 1e30
	var p_1e30: int = econ_ov.calc_pending_permits()
	econ_ov.lifetime_scrap = 1e120
	econ_ov.run_scrap = 1e120
	var p_1e120: int = econ_ov.calc_pending_permits()
	econ_ov.lifetime_scrap = INF
	econ_ov.run_scrap = INF
	var p_inf: int = econ_ov.calc_pending_permits()
	econ_ov.lifetime_scrap = NAN
	econ_ov.run_scrap = NAN
	var p_nan: int = econ_ov.calc_pending_permits()
	_assert(
		p_1e30 > 0 and p_1e30 <= int(BalanceConfigScript.MAX_SAFE_PERMITS)
		and p_1e120 == int(BalanceConfigScript.MAX_SAFE_PERMITS)
		and p_inf == int(BalanceConfigScript.MAX_SAFE_PERMITS)
		and p_nan == 0,
		"int64 Permit overflow guard: 1e30=%d, 1e120=%d, INF=%d, NAN=%d (all non-negative & bounded)"
		% [p_1e30, p_1e120, p_inf, p_nan]
	)

	# Perform Ascension -> unlock Permits -> Post-Ascension Stage 4 Clear emits currency_unlocked('relics')!
	var asc_res: Dictionary = econ_asc.perform_ascension()
	_assert(
		bool(asc_res.get("ok", false))
		and econ_asc.demolition_permits == 3
		and econ_asc.total_ascensions == 1
		and econ_asc.core_shards == 40
		and econ_asc.ledger.is_unlocked("permits")
		and not econ_asc.ledger.is_unlocked("relics"),
		"perform_ascension unlocks Permits, preserves Core Shards, keeps Relics double-locked until Stage 4+"
	)

	var c4_post: Dictionary = econ_asc.record_stage_clear(4, 0)
	var saw_relic_unlock: bool = false
	for uev: Dictionary in (c4_post.get("unlocked_events", []) as Array):
		if str(uev.get("currency", "")) == "relics":
			saw_relic_unlock = true
	_assert(saw_relic_unlock and econ_asc.ledger.is_unlocked("relics") and econ_asc.relics >= 2,
		"Post-Ascension Stage 4 clear emits currency_unlocked('relics') without swallowing (relics=%d)" % econ_asc.relics)

	# Veteran Crew Charter survives Ascension
	var buy_charter: Dictionary = econ_asc.try_buy("asc_starter_squad", 1)
	_assert(bool(buy_charter.get("ok", false)), "Buys Ascension Blueprint asc_starter_squad")
	econ_asc.lifetime_scrap = BalanceConfigScript.next_permit_scrap_threshold(4) # 5 total permits (+2 new)
	econ_asc.run_scrap = econ_asc.lifetime_scrap
	var asc2: Dictionary = econ_asc.perform_ascension()
	_assert(
		bool(asc2.get("ok", false))
		and econ_asc.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) == 3
		and econ_asc.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) == 2
		and econ_asc.relics >= 2,
		"Veteran Crew Charter & Obsidian Relics persist cleanly across subsequent Ascensions"
	)


# ==============================================================================
# 4. SaveManager v2 SHA-256 Envelope + Offline Progress (Isolated Save Path!)
# ==============================================================================
func _test_save_manager_v2_envelope_and_offline_progress() -> void:
	SaveManagerScript.set_save_path_override(TEST_SAVE_PATH)
	SaveManagerScript.reset_save(null)

	var sim_a := GameSim.new()
	sim_a.start_new_run()
	sim_a.economy.scrap = 123456.0
	sim_a.economy.run_scrap = 123456.0
	sim_a.economy.lifetime_scrap = 987654.0
	sim_a.economy.add_core_shards(17)
	sim_a.economy.demolition_permits = 4
	sim_a.economy.total_permits_earned = 6
	sim_a.economy.ema_scrap_per_sec = 1000.0
	sim_a.economy.try_buy("crew_rookie_batter", 1)
	sim_a.economy.try_buy("crew_pitching_cannon", 1)
	sim_a.stage_number = 3

	var saved_ok: bool = SaveManagerScript.save_game(sim_a, null)
	_assert(saved_ok and FileAccess.file_exists(TEST_SAVE_PATH), "SaveManager v2 writes SHA-256 enveloped JSON")

	# Immediate reload (< 30s -> 0 offline payout)
	var sim_b := GameSim.new()
	var load_imm: Dictionary = SaveManagerScript.load_game(sim_b, null)
	_assert(
		bool(load_imm.get("loaded", false))
		and int(load_imm.get("schema", 0)) == 2
		and is_equal_approx(float(load_imm.get("offline_scrap", -1.0)), 0.0)
		and sim_b.economy.core_shards == 17
		and sim_b.economy.demolition_permits == 4
		and sim_b.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) == 1
		and sim_b.stage_number == 3,
		"SaveManager v2 immediate load restores 5-currency state with 0s offline payout (<30s guard)"
	)

	# Re-sign payload with SaveManager.wrap_envelope() at -10h -> clamped to 4.0h base cap (60% eff)
	var raw_f: FileAccess = FileAccess.open(TEST_SAVE_PATH, FileAccess.READ)
	var env_root: Dictionary = JSON.parse_string(raw_f.get_as_text()) as Dictionary
	raw_f.close()
	var payload: Dictionary = (env_root["payload"] as Dictionary).duplicate(true)
	var now_u: int = int(Time.get_unix_time_from_system())
	var ts_10h_ago: int = now_u - int(10.0 * 3600.0)
	var signed_10h: Dictionary = SaveManagerScript.wrap_envelope(payload, ts_10h_ago)
	var wf: FileAccess = FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	wf.store_string(JSON.stringify(signed_10h, "", true))
	wf.close()

	var sim_off := GameSim.new()
	var load_off: Dictionary = SaveManagerScript.load_game(sim_off, null)
	var expected_4h: float = 1000.0 * (BalanceConfigScript.OFFLINE_BASE_HOURS * 3600.0) * BalanceConfigScript.OFFLINE_BASE_EFFICIENCY
	_assert(
		bool(load_off.get("loaded", false))
		and is_equal_approx(float(load_off.get("offline_seconds", 0.0)), BalanceConfigScript.OFFLINE_BASE_HOURS * 3600.0)
		and absf(float(load_off.get("offline_scrap", 0.0)) - expected_4h) < 10.0,
		"SaveManager v2 signed envelope offline progress clamps 10h to 4h base cap (payout=%.0f)"
		% float(load_off.get("offline_scrap", 0.0))
	)

	# Re-sign payload with future timestamp (+2h clock skew) -> strictly 0 payout
	var signed_future: Dictionary = SaveManagerScript.wrap_envelope(payload, now_u + 7200)
	var wf2: FileAccess = FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	wf2.store_string(JSON.stringify(signed_future, "", true))
	wf2.close()
	var sim_skew := GameSim.new()
	var load_skew: Dictionary = SaveManagerScript.load_game(sim_skew, null)
	_assert(
		bool(load_skew.get("loaded", false))
		and float(load_skew.get("offline_seconds", -1.0)) == 0.0
		and float(load_skew.get("offline_scrap", -1.0)) == 0.0,
		"SaveManager v2 backward clock-skew guard grants strictly 0 offline payout"
	)

	SaveManagerScript.reset_save(null)
	SaveManagerScript.clear_save_path_override()


# ==============================================================================
# 5. Rust gdext VoxelKernel 0.3.0 + Dynamic Plot Tiers 0..3 (BalanceConfig) + Palettes
# ==============================================================================
func _test_rust_kernel_030_tiers_and_palettes() -> void:
	var grid := VoxelGrid.new()
	var kernel: Object = grid.get_kernel()
	_assert(kernel != null, "Rust gdext VoxelKernel loaded and active")
	var kver: String = str(kernel.call(&"get_kernel_version")) if kernel != null and kernel.has_method(&"get_kernel_version") else ""
	_assert(kver == "voxel_kernel_rust_0.3.0", "Rust VoxelKernel version == voxel_kernel_rust_0.3.0 (got %s)" % kver)

	for t: int in range(BalanceConfigScript.PLOT_TIER_MIN, BalanceConfigScript.PLOT_TIER_MAX + 1):
		var spec: Dictionary = BalanceConfigScript.PLOT_TIERS[t]
		var ew: int = int(spec["grid_w"])
		var eh: int = int(spec["grid_h"])
		var ed: int = int(spec["grid_d"])
		var exp_chunks: int = (ew / BalanceConfigScript.CHUNK_SIZE) * (eh / BalanceConfigScript.CHUNK_SIZE) * (ed / BalanceConfigScript.CHUNK_SIZE)
		var exp_origin: Vector3 = spec["origin"]
		grid.set_plot_tier(t)
		var wb: Dictionary = kernel.call(&"get_world_bounds")
		_assert(
			grid.width == ew and grid.height == eh and grid.depth == ed
			and grid.total_chunks == exp_chunks
			and grid.total_chunks <= VoxelTypes.MAX_TOTAL_CHUNKS
			and kernel.call(&"get_active_plot_bounds").get("grid_dims") == Vector3i(ew, eh, ed)
			and grid.court_max.y > grid.height * grid.voxel_size
			and (wb.get("court_max", Vector3.ZERO) as Vector3).is_equal_approx(spec["court_max"])
			and grid.origin.is_equal_approx(exp_origin)
			and (wb.get("origin", Vector3.ZERO) as Vector3).is_equal_approx(exp_origin),
			"Plot Tier %d synced to BalanceConfig & Rust 0.3.0 (%dx%dx%d, %d chunks)"
			% [t, grid.width, grid.height, grid.depth, grid.total_chunks]
		)

	# Verify the smelter ridge, crystal crown, gear and pipe voxels above the previous 32/48-cell ceilings.
	for sample: Array in [[1, 0, 31, 32, 13], [4, 2, 46, 62, 21], [5, 2, 54, 59, 42], [6, 3, 47, 58, 17]]:
		StageBuilder.build_incremental_stage(sample[0], sample[1], 1, grid)
		_assert(grid.get_mat(sample[2], sample[3], sample[4]) != 0, "Full landmark height on stage %d" % sample[0])

	grid.set_plot_tier(2)
	var all_mats: Dictionary = VoxelPalettes.get_all_materials()
	_assert(all_mats.size() >= 48, "Palettes defines full material set (%d materials)" % all_mats.size())
	_assert(VoxelPalettes.get_material(VoxelPalettes.MAT_BEDROCK).hardness == 255, "MAT_BEDROCK has hardness 255")
	_assert(VoxelPalettes.get_material(VoxelPalettes.MAT_REINFORCED).hp == 5, "MAT_REINFORCED has 5 HP")
	_assert(VoxelPalettes.get_material(VoxelPalettes.MAT_TURRET).kind == VoxelTypes.BrickKind.TURRET, "MAT_TURRET is TURRET")
	_assert(VoxelPalettes.get_material(VoxelPalettes.MAT_MAGMA_SLAG).kind == VoxelTypes.BrickKind.MAGMA_SLAG, "MAT_MAGMA_SLAG is MAGMA_SLAG")
	_assert(VoxelTypes.MAX_SIM_BALLS == BalanceConfigScript.MAX_SIM_BALLS, "VoxelTypes.MAX_SIM_BALLS matches BalanceConfig (50)")


# ==============================================================================
# 6. 50-Ball Rust Batch + 0% Overhead + Split-Gates + >50 Overcharge + Coalescing
# ==============================================================================
func _test_50_ball_rust_batch_split_gates_and_coalescing() -> void:
	var grid := VoxelGrid.new()
	grid.set_plot_tier(2)
	var cx_mid: int = grid.width / 2
	grid.begin_bulk_edit()
	grid.fill_box(0, 0, 0, grid.width - 1, 0, grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	# Full-width centered rebound wall on Tier 2 (96x64x112)
	grid.fill_box(8, 2, 26, grid.width - 9, 36, 27, VoxelPalettes.MAT_BEDROCK)
	grid.end_bulk_edit()

	var wall_z: float = grid.origin.z + 28.0 * grid.voxel_size
	var tempo := VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)
	var ppos := VoxelTypes.PLAYER_SPAWN_POS

	var balls: Array[VoxelTypes.BallState] = []
	for i: int in range(50):
		var b := VoxelTypes.BallState.new()
		b.id = i
		b.active = true
		var bx: float = lerpf(-14.0, 14.0, float(i) / 49.0)
		var by: float = lerpf(3.0, 15.0, float(i % 10) / 9.0)
		b.pos = Vector3(bx, by, wall_z + 1.1)
		b.prev_pos = b.pos
		b.speed = 32.0
		b.vel = Vector3(sin(float(i)) * 4.0, 4.0, -30.0).normalized() * 32.0
		b.return_gravity = tempo.return_gravity
		balls.append(b)

	var bounced_seen := PackedByteArray()
	bounced_seen.resize(50)
	bounced_seen.fill(0)
	var arrived_ok: int = 0
	var overhead_count: int = 0
	var arrived_flag := PackedByteArray()
	arrived_flag.resize(50)
	arrived_flag.fill(0)

	for _step: int in range(900):
		SweptPhysics.step_balls(balls, grid, DT, ppos, tempo)
		for i: int in range(50):
			var b: VoxelTypes.BallState = balls[i]
			if not b.active or arrived_flag[i] == 1:
				continue
			if b.vel.z > 0.0:
				bounced_seen[i] = 1
				if b.pos.z >= ppos.z - 1.0:
					arrived_flag[i] = 1
					if b.pos.y > 4.0:
						overhead_count += 1
					elif b.pos.y >= 0.8:
						arrived_ok += 1

	var total_bounced: int = 0
	for i: int in range(50):
		total_bounced += int(bounced_seen[i])
	_assert(
		total_bounced == 50 and arrived_ok >= 45 and overhead_count == 0,
		"Rust 0.3.0 step_balls_batch (50 simultaneous balls): %d/50 bounced, %d/50 hittable, 0%% overhead (%d overhead)"
		% [total_bounced, arrived_ok, overhead_count]
	)

	# Split-Gate cloning (x2) + >50 Overcharge dmg_mult conversion
	var sg := VoxelTypes.SplitGateState.new()
	sg.active = true
	sg.pos = Vector3(0.0, 5.0, -14.0)
	sg.half_extents = Vector3(3.0, 3.0, 0.7)
	sg.mult = 2
	var gates: Array[VoxelTypes.SplitGateState] = [sg]

	var sb_pool: Array[VoxelTypes.BallState] = []
	for i: int in range(50):
		var bb := VoxelTypes.BallState.new()
		bb.id = i
		bb.active = false
		bb.dmg_mult = 1.0
		sb_pool.append(bb)

	sb_pool[0].active = true
	sb_pool[0].pos = Vector3(0.0, 5.0, -13.0)
	sb_pool[0].prev_pos = sb_pool[0].pos
	sb_pool[0].vel = Vector3(0.0, 0.0, -24.0)
	sb_pool[0].speed = 24.0
	var saw_split: bool = false
	for _s: int in range(15):
		for ev: Dictionary in SweptPhysics.step_balls(sb_pool, grid, DT, ppos, tempo, gates):
			if str(ev.get("type", "")) == "split_gate":
				saw_split = true
	var active_after_split: int = 0
	for bb: VoxelTypes.BallState in sb_pool:
		if bb.active:
			active_after_split += 1
	_assert(saw_split and active_after_split >= 2, "Split-Gate clones passing ball cleanly (active=%d)" % active_after_split)

	for i: int in range(50):
		sb_pool[i].active = true
		sb_pool[i].split_gen = 0
		sb_pool[i].dmg_mult = 1.0
		sb_pool[i].pos = Vector3(lerpf(-6.0, 6.0, float(i) / 49.0), 6.0, -20.0)
		sb_pool[i].prev_pos = sb_pool[i].pos
		sb_pool[i].vel = Vector3(0.0, 0.0, -18.0)
		sb_pool[i].speed = 18.0
	sb_pool[0].pos = Vector3(0.0, 5.0, -13.0)
	sb_pool[0].prev_pos = sb_pool[0].pos
	sb_pool[0].vel = Vector3(0.0, 0.0, -24.0)
	sb_pool[0].speed = 24.0
	for _s: int in range(15):
		SweptPhysics.step_balls(sb_pool, grid, DT, ppos, tempo, gates)
	_assert(sb_pool[0].dmg_mult >= 3.9,
		"Split-Gate >50 ball cap converts excess into Overcharge dmg_mult (got %.2fx)" % sb_pool[0].dmg_mult)

	# Spatial Crater Coalescing (<= 6/frame) & 80ms Collapse Coalescing
	grid.clear()
	grid.begin_bulk_edit()
	grid.fill_box(0, 0, 0, grid.width - 1, 0, grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	grid.fill_box(cx_mid - 16, 1, 44, cx_mid + 16, 12, 52, VoxelPalettes.MAT_TIMBER_OAK)
	grid.end_bulk_edit()

	for k: int in range(12):
		var cpos: Vector3 = grid.cell_to_world_center(Vector3i(cx_mid - 12 + k * 2, 6, 48))
		grid.queue_crater(cpos, 2.2, 6.0, VoxelTypes.Element.FIRE, 100 + k)
	_assert(grid.has_queued_craters(), "VoxelGrid.queue_crater enqueues craters for spatial coalescing")
	var flushed: Array[Dictionary] = grid.flush_craters(6)
	_assert(flushed.size() > 0 and flushed.size() <= 6,
		"VoxelGrid.flush_craters caps execution at <= 6 coalesced craters/frame (flushed=%d)" % flushed.size())
	_assert(is_equal_approx(VoxelGrid.COLLAPSE_CHECK_INTERVAL, 0.080),
		"VoxelGrid.COLLAPSE_CHECK_INTERVAL == 0.080s")


# ==============================================================================
# 7. WorkerSim (10 Crew + PLAYER_RESERVED), Charge Swings, Bunt 0.65x, Piñata, Zero Game Over
# ==============================================================================
func _test_workers_charge_swing_bunt_pinata_and_zero_gameover() -> void:
	var sim := GameSim.new()
	sim.start_new_run()

	sim.economy.scrap = 1e18
	sim.economy.run_scrap = 1e18
	sim.economy.lifetime_scrap = 1e18
	sim.economy.add_core_shards(500)
	for entry: Dictionary in EconomyCatalogScript.get_tab_entries("CREW"):
		var res: Dictionary = sim.try_buy_upgrade(str(entry["id"]), 1)
		_assert(bool(res.get("ok", false)), "Hire crew unit: %s" % str(entry["id"]))

	_assert(sim.phase == VoxelTypes.GamePhase.PLAYING, "Hiring Pitching Cannon auto-resumes PLAYING")
	_assert(sim.workers.split_gates.size() >= 1, "Hiring Split-Gate Projector activates in-arena Split Gate")

	# PLAYER_RESERVED non-stealing + backline dive-save
	var rb := sim.balls[0]
	rb.active = true
	rb.reserved_for_player = true
	rb.worker_shot = false
	rb.pos = Vector3(sim.player.state.pos.x, 2.0, sim.player.state.pos.z - 0.3)
	rb.prev_pos = rb.pos
	rb.vel = Vector3(0.0, 0.0, 14.0)
	rb.speed = 14.0
	for w: VoxelTypes.CrewMemberState in sim.workers.crew:
		if w.active and (w.unit_type == VoxelTypes.CrewUnitId.ROOKIE_BATTER or w.unit_type == VoxelTypes.CrewUnitId.PRO_SLUGGER):
			w.swing_timer = 0.0
			w.pos = Vector3(rb.pos.x, VoxelTypes.APRON_GROUND_Y, rb.pos.z + 0.55)
	var stolen: bool = false
	for we: Dictionary in sim.workers.step(sim, DT):
		if str(we.get("type", "")) == "worker_hit" and int(we.get("ball_id", -1)) == rb.id:
			stolen = true
	_assert(not stolen and rb.vel.z > 0.0 and rb.reserved_for_player,
		"WorkerSim: AI Batters NEVER steal PLAYER_RESERVED ball in player's zone")

	rb.pos = Vector3(sim.player.state.pos.x + 2.0, 2.0, sim.player.state.pos.z + WorkerSimScript.DIVE_SAVE_Z_OFFSET + 0.45)
	rb.prev_pos = rb.pos
	rb.vel = Vector3(0.0, 0.0, 14.0)
	for w: VoxelTypes.CrewMemberState in sim.workers.crew:
		if w.active and (w.unit_type == VoxelTypes.CrewUnitId.ROOKIE_BATTER or w.unit_type == VoxelTypes.CrewUnitId.PRO_SLUGGER):
			w.swing_timer = 0.0
			w.pos = Vector3(rb.pos.x, VoxelTypes.APRON_GROUND_Y, rb.pos.z + 0.55)
	var saved_by_dive: bool = false
	for we: Dictionary in sim.workers.step(sim, DT):
		if str(we.get("type", "")) == "worker_hit" and int(we.get("ball_id", -1)) == rb.id:
			saved_by_dive = true
	_assert(saved_by_dive and rb.vel.z < 0.0, "WorkerSim: AI Batter executes backline dive-save rescue")

	# Orbital Wrecking Beam & TNT Sapper
	for w: VoxelTypes.CrewMemberState in sim.workers.crew:
		w.swing_timer = 0.0
	sim.workers._orbital_cooldown = 0.01
	sim.workers._sapper_timer = 0.01
	var saw_orbital: bool = false
	var saw_sapper: bool = false
	for _t: int in range(30):
		for ev: Dictionary in sim.step(DT):
			if str(ev.get("type", "")) == "orbital_strike":
				saw_orbital = true
			elif str(ev.get("type", "")) == "sapper_blast":
				saw_sapper = true
	_assert(saw_orbital and saw_sapper, "WorkerSim: Orbital Wrecking Beam & TNT Sapper fire cleanly")

	# Hold-to-Charge Cataclysm Swing (zero extra windup when coiled!)
	var sim_c := GameSim.new()
	sim_c.start_new_run()
	sim_c.launch_serve()
	sim_c.economy.ema_scrap_per_sec = 25000.0
	sim_c.set_charge_held(true)
	for _t: int in range(110):
		sim_c.step(DT)
	_assert(sim_c.weapon_solver.charge_tier == 3 and sim_c.charge_ratio >= 0.99, "Hold-to-Charge Cataclysm reaches Tier 3")
	var sc: Vector3 = sim_c.player.get_strike_center()
	var cb := sim_c.balls[0]
	cb.active = true
	cb.pos = Vector3(sc.x, sc.y, sc.z - 0.05)
	cb.prev_pos = Vector3(sc.x, sc.y, sc.z - 0.25)
	cb.vel = Vector3(0.0, 0.0, 15.0)
	cb.speed = 15.0
	sim_c.set_charge_held(false)
	_assert(sim_c.weapon_solver.swing_phase == VoxelTypes.SwingPhase.ACTIVE,
		"Hold-to-Charge release enters ACTIVE immediately (0ms windup lag)")
	var saw_charge_hit: bool = false
	for _t: int in range(10):
		for ev: Dictionary in sim_c.step(DT):
			if str(ev.get("type", "")) == "bat_hit" and int(ev.get("charge_tier", 0)) >= 3:
				saw_charge_hit = true
	_assert(saw_charge_hit and cb.dmg_mult >= 5.0, "Cataclysm Tier-3 Swing deals >= 5x damage + Crew DPS scaling (%.2fx)" % cb.dmg_mult)

	# Bunt 0.65x slow-down
	sim_c.weapon_solver.reset()
	sim_c.set_bunt(true)
	cb.active = true
	cb.pos = Vector3(sc.x, sc.y, sc.z - 0.04)
	cb.prev_pos = Vector3(sc.x, sc.y, sc.z - 0.22)
	cb.vel = Vector3(0.0, 0.0, 16.0)
	cb.speed = 16.0
	var saw_bunt: bool = false
	for _t: int in range(8):
		for ev: Dictionary in sim_c.step(DT):
			if str(ev.get("type", "")) == "bat_hit" and int(ev.get("grade", 0)) == VoxelTypes.HitGrade.BUNT:
				saw_bunt = true
	_assert(saw_bunt and cb.vel.z < 0.0 and cb.speed <= 16.0 * WeaponSolver.BUNT_SLOW_MULT + 2.5,
		"Bunt (RMB) absorbs returning speed to ~0.65x (spd=%.2f)" % cb.speed)
	sim_c.set_bunt(false)

	# Golden Voxel Piñata direct bat smash
	sim_c.golden_pinata.active = true
	sim_c.golden_pinata.pos = sim_c.player.get_strike_center() + Vector3(0.0, 0.0, -0.1)
	sim_c.golden_pinata.radius = 0.9
	sim_c.weapon_solver.reset()
	sim_c.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	sim_c.weapon_solver.phase_timer = sim_c.weapon.active_time
	var saw_pinata: bool = false
	for ev: Dictionary in sim_c.step(DT):
		if str(ev.get("type", "")) == "golden_pinata_smashed":
			saw_pinata = true
	_assert(saw_pinata and not sim_c.golden_pinata.active and not sim_c.economy.active_frenzies.is_empty(),
		"Golden Voxel Piñata direct player smash activates Frenzy")

	# Zero Game Over ball recycling
	var sim_z := GameSim.new()
	sim_z.start_new_run()
	sim_z.launch_serve()
	var z_b := sim_z.balls[0]
	z_b.pos = Vector3(0.0, 3.0, sim_z.grid.court_max.z - 0.1)
	z_b.prev_pos = z_b.pos - Vector3(0.0, 0.0, 0.2)
	z_b.vel = Vector3(0.0, 0.0, 18.0)
	z_b.speed = 18.0
	for _t: int in range(10):
		sim_z.step(DT)
	_assert(sim_z.phase != VoxelTypes.GamePhase.GAME_OVER and sim_z.lives == GameSim.STARTING_LIVES,
		"Zero Game Over: missed ball never enters GAME_OVER")


# ==============================================================================
# 8. Monumental Incremental Stages 0..8, Plot Tier Non-Bypass & .vox
# ==============================================================================
func _test_incremental_stages_plot_tier_gate_and_vox_importer() -> void:
	var grid := VoxelGrid.new()
	for s_idx: int in range(9):
		var meta: VoxelTypes.StageMetadata = StageBuilder.build_incremental_stage(s_idx, -1, 1 + (s_idx / 4), grid)
		var cores: Array[Vector3] = grid.get_core_world_positions()
		var bedrock_ok: bool = (
			grid.get_mat(0, 0, 0) == VoxelPalettes.MAT_BEDROCK
			and grid.get_mat(grid.width - 1, 0, grid.depth - 1) == VoxelPalettes.MAT_BEDROCK
		)
		_assert(
			meta != null and not meta.name.is_empty()
			and grid.total_cores >= 6
			and cores.size() == grid.total_cores
			and grid.solid_count >= 20000
			and bedrock_ok,
			"Incremental Stage %d (%s, Tier %d): %d voxels, %d cores, bedrock=%s"
			% [s_idx, meta.name, grid.plot_tier, grid.solid_count, grid.total_cores, str(bedrock_ok)]
		)

	# Verify Plot Expansion Non-Bypass: advancing stages without buying exp_plot_tier_1 stays on Tier 0!
	var sim := GameSim.new()
	sim.start_new_run()
	sim.next_stage()
	sim.next_stage()
	_assert(sim.economy.plot_tier_unlocked == 0 and sim.plot_tier == 0 and sim.stage_number == 3,
		"Plot Tier non-bypass: advancing to Stage 3 does NOT freely unlock Plot Tier 1")

	# Auto-Advance + Farm Current Tier
	sim.start_new_run()
	sim.launch_serve()
	sim.economy.auto_advance_enabled = true
	sim.economy.farm_current_tier = true
	var start_stage_num: int = sim.stage_number
	for i: int in range(sim.grid.materials.size()):
		var m: int = sim.grid.materials[i]
		if m != 0 and VoxelPalettes._mat_kind[m] == VoxelTypes.BrickKind.CORE:
			var slice: int = sim.grid.width * sim.grid.height
			var cz: int = i / slice
			var rem: int = i - cz * slice
			var cy: int = rem / sim.grid.width
			var cx: int = rem - cy * sim.grid.width
			sim.grid.damage_cell(Vector3i(cx, cy, cz), 255, true)
	sim.step(DT)
	_assert(sim.phase == VoxelTypes.GamePhase.EXPANDING, "Auto-Advance enters EXPANDING avalanche on stage clear")
	for _t: int in range(260):
		sim.step(DT)
	_assert(sim.stage_number == start_stage_num, "Farm Current Tier rebuilds same stage without forced jump")

	# Incremental Stages 0..4 rapid rebuild check via StageBuilder.build_incremental_stage()
	grid.set_plot_tier(2)
	for s: int in range(5):
		var meta_inc: VoxelTypes.StageMetadata = StageBuilder.build_incremental_stage(s, 2, 1, grid)
		var title: String = meta_inc.name if meta_inc != null else ""
		_assert(not title.is_empty() and grid.total_cores >= 4 and grid.solid_count > 10000,
			"Incremental Stage %d (%s): valid (%d voxels, %d cores)" % [s, title, grid.solid_count, grid.total_cores])

	# MagicaVoxel .vox binary round-trip
	var vox_list: Array[Vector4i] = [
		Vector4i(1, 1, 0, 10),
		Vector4i(2, 1, 0, 10),
		Vector4i(1, 2, 1, 241),
		Vector4i(2, 2, 1, 243),
		Vector4i(2, 2, 2, 250),
	]
	var bytes: PackedByteArray = VoxImporterScript.encode_minimal_vox(Vector3i(4, 4, 4), vox_list)
	var vgrid := VoxelGrid.new()
	var imp: Dictionary = VoxImporterScript.load_from_bytes(bytes, vgrid)
	_assert(
		bool(imp.get("ok", false)) and int(imp.get("voxels_placed", 0)) == 5
		and int(imp.get("cores", 0)) >= 1 and vgrid.get_mat(0, 0, 0) == VoxelPalettes.MAT_BEDROCK,
		"VoxImporter binary round-trip: ok=true, placed=5, cores>=1"
	)


# ==============================================================================
# 9. PlayerController Locomotion, Grounded Crater Step-Up & Airborne No-Ledge-Snap
# ==============================================================================
func _test_player_controller_locomotion_dash_jump_stepup_and_airborne() -> void:
	var grid := VoxelGrid.new()
	grid.set_plot_tier(2)
	var cx: int = grid.width / 2 # Centered on X = 0.0 (cell 48 on Tier 2 width 96!)
	var z_ledge_hi: int = grid.world_to_cell(Vector3(0.0, 1.0, -7.5)).z
	var z_ledge_lo: int = z_ledge_hi - 6
	grid.begin_bulk_edit()
	grid.fill_box(0, 0, 0, grid.width - 1, 0, grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	grid.fill_box(0, 1, z_ledge_lo - 4, grid.width - 1, 1, grid.depth - 1, VoxelPalettes.MAT_COBBLE)
	# 2-voxel (0.9375u <= 0.96u MAX_STEP_UP) crater ledge centered on X = 0.0
	grid.fill_box(cx - 5, 2, z_ledge_lo, cx + 5, 3, z_ledge_hi, VoxelPalettes.MAT_COBBLE)
	grid.end_bulk_edit()

	var pspec: Dictionary = BalanceConfigScript.PLOT_TIERS[2]
	var pc := PlayerController.new()
	pc.set_infield_bounds(float(pspec["player_min_x"]), float(pspec["player_max_x"]), float(pspec["player_min_z"]), float(pspec["player_max_z"]))
	pc.reset(Vector3(0.0, BalanceConfigScript.APRON_GROUND_Y, -6.2))
	pc.set_aim(0.0, 0.05, Vector3(0.0, 5.0, -35.0))
	pc.set_move_input(Vector2(0.0, -1.0))
	for _i: int in range(40):
		pc.step(grid, DT)
	_assert(pc.state.pos.z < -7.8 and pc.state.pos.y >= 1.80 and pc.state.grounded,
		"PlayerController: grounded WASD steps smoothly up 0.9375u crater ledge (z=%.2f, y=%.2f)" % [pc.state.pos.z, pc.state.pos.y])

	# Airborne no-ledge-snap guard: falling near 1.875u ledge at y=1.30 must NOT snap upward to 1.875!
	pc.reset(Vector3(0.0, 1.30, -8.5))
	pc.state.grounded = false
	pc.state.vel = Vector3(0.0, -2.5, 0.0)
	pc.set_move_input(Vector2.ZERO)
	pc.step(grid, DT)
	_assert(pc.state.pos.y < 1.45, "PlayerController: airborne falling player does NOT snap upward onto 2-voxel ledge (y=%.2f)" % pc.state.pos.y)

	# Dash + cooldown reset + Jump + Air-Slam
	pc.reset(BalanceConfigScript.PLAYER_SPAWN_POS)
	pc.set_move_input(Vector2(1.0, 0.0))
	pc.request_dash()
	var saw_dash: bool = false
	for ev: Dictionary in pc.step(grid, DT):
		if str(ev.get("type", "")) == "player_dash":
			saw_dash = true
	_assert(saw_dash and pc.state.dashing and pc.state.dash_cooldown > 0.0, "PlayerController: Dash activates burst & cooldown")
	pc.reset_dash_cooldown()
	_assert(pc.state.dash_cooldown == 0.0, "PlayerController: Sweet-Spot reset_dash_cooldown() clears cooldown")

	pc.reset(BalanceConfigScript.PLAYER_SPAWN_POS)
	pc.set_move_input(Vector2.ZERO)
	pc.request_jump()
	pc.step(grid, DT)
	for _i: int in range(18):
		pc.step(grid, DT)
	pc.trigger_air_slam_stall()
	_assert(pc.state.air_slam, "PlayerController: Air-Slam hang-time activates while airborne")
	for _i: int in range(160):
		pc.step(grid, DT)
	_assert(pc.state.grounded and not pc.state.air_slam, "PlayerController: lands cleanly on apron & clears Air-Slam")


# ==============================================================================
# 10. 3D Batting, Zero-Assist Serve, Ballistic Returns & 1-Hop Tennis Rule
# ==============================================================================
func _test_3d_batting_ballistic_returns_and_1hop_rule() -> void:
	var cfg: VoxelTypes.WeaponConfig = VoxelTypes.WeaponConfig.slugger_bat()
	var solver := WeaponSolver.new(cfg)
	var pc := PlayerController.new()
	pc.reset(BalanceConfigScript.PLAYER_SPAWN_POS)

	var target_pt := Vector3(-6.0, 8.5, -34.0)
	pc.set_aim(0.18, 0.14, target_pt)
	var serve_pos: Vector3 = pc.get_serve_ball_pos()
	var serve_vel: Vector3 = solver.compute_serve_velocity(pc, serve_pos)
	var angle_err_deg: float = rad_to_deg((target_pt - serve_pos).normalized().angle_to(serve_vel.normalized()))
	_assert(angle_err_deg < 0.25, "3D Serve: strictly 0.0 deg aim-assist along crosshair ray (err=%.3f deg)" % angle_err_deg)

	var grid := VoxelGrid.new()
	grid.set_plot_tier(2)
	var b := VoxelTypes.BallState.new()
	b.active = true
	b.id = 0
	b.pos = Vector3(0.0, 2.0, -2.5)
	b.prev_pos = b.pos
	b.speed = 16.0
	b.vel = Vector3(0.0, -8.5, 13.5)
	b.return_gravity = 13.0
	var saw_hop: bool = false
	for _i: int in range(30):
		for ev: Dictionary in SweptPhysics.step_ball(b, grid, DT):
			if str(ev.get("type", "")) == "forecourt_hop":
				saw_hop = true
		if saw_hop:
			break
	_assert(saw_hop and b.active and b.forecourt_bounces == 1 and b.vel.y > 4.0 and b.vel.y < 10.5,
		"1-Hop Tennis Rule: 1st forecourt bounce pops cleanly (vy=%.2f)" % b.vel.y)

	b.pos = Vector3(0.0, 1.9, 0.5)
	b.prev_pos = b.pos
	b.vel = Vector3(0.0, -10.0, 14.0)
	b.speed = 16.0
	var saw_double_bounce: bool = false
	for _i: int in range(35):
		for ev: Dictionary in SweptPhysics.step_ball(b, grid, DT):
			if str(ev.get("type", "")) == "ball_missed" and str(ev.get("reason", "")) == "double_bounce":
				saw_double_bounce = true
	_assert(saw_double_bounce and not b.active, "1-Hop Tennis Rule: 2nd forecourt bounce emits double_bounce miss")

	var sim := GameSim.new()
	sim.load_incremental_stage(0, 0, 1, false)
	sim.launch_serve()
	_assert(sim.time_to_impact < 0.0 and sim.return_arc_points.is_empty(), "Return-only telegraph: inactive on outbound serve")

	sim.player.reset(BalanceConfigScript.PLAYER_SPAWN_POS)
	sim.player.state.dash_cooldown = 0.5
	var b0: VoxelTypes.BallState = sim.balls[0]
	b0.active = true
	b0.pos = Vector3(2.2, 2.4, 0.2)
	b0.prev_pos = Vector3(2.2, 2.4, 0.0)
	b0.speed = 17.0
	b0.vel = Vector3(0.0, 1.5, 17.0)
	b0.return_gravity = sim.tempo.return_gravity
	sim.step(DT)
	_assert(sim.time_to_impact > 0.0 and sim.return_arc_points.size() == GameSim.RETURN_ARC_SAMPLES,
		"Return-only ballistic telegraph active on returning ball (%d arc points)" % sim.return_arc_points.size())

	sim.weapon_solver.reset()
	sim.player.reset(BalanceConfigScript.PLAYER_SPAWN_POS)
	sim.player.state.dash_cooldown = 0.5
	var sc: Vector3 = sim.player.get_strike_center()
	b0.pos = Vector3(sc.x, sc.y, sc.z - 0.08)
	b0.prev_pos = Vector3(sc.x, sc.y, sc.z - 0.25)
	b0.vel = Vector3(0.0, 0.0, 17.0)
	b0.speed = 17.0
	sim.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	sim.weapon_solver.phase_timer = sim.weapon.active_time
	var got_sweet: bool = false
	for ev: Dictionary in sim.step(DT):
		if str(ev.get("type", "")) == "bat_hit" and int(ev.get("grade", 0)) == VoxelTypes.HitGrade.SWEET_SPOT:
			got_sweet = true
	_assert(got_sweet and sim.player.state.dash_cooldown == 0.0, "3D Batting: Sweet-Spot detected & resets Dash cooldown")


# ==============================================================================
# 11. Live A/B/C Tempo Switching Mid-Rally
# ==============================================================================
func _test_live_tempo_presets_abc() -> void:
	var sim := GameSim.new()
	sim.load_incremental_stage(0, 0, 1, false)
	sim.launch_serve()
	_assert(sim.tempo_preset == VoxelTypes.TempoPreset.BALANCED and sim.tempo.code == "B", "Tempo defaults to Preset B")

	sim.set_tempo_preset(VoxelTypes.TempoPreset.FAST)
	var fast_base: float = sim.weapon.base_speed
	var fast_sweet: float = sim.weapon.sweet_spot_window
	sim.set_tempo_preset(VoxelTypes.TempoPreset.DELIBERATE)
	var delib_base: float = sim.weapon.base_speed
	var delib_sweet: float = sim.weapon.sweet_spot_window
	_assert(sim.tempo.code == "C" and delib_base < fast_base and delib_sweet > fast_sweet,
		"Tempo A/B/C scales speeds & windows cleanly (base %.1f>%.1f, sweet %.3f<%.3f)"
		% [fast_base, delib_base, fast_sweet, delib_sweet])


# ==============================================================================
# 12. Anti-Tunneling (Centered Tier-2 Wall + Forecourt Outside-Grid Fat-Ray DDA) & Min-Vz
# ==============================================================================
func _test_anti_tunneling_forecourt_dda_and_min_vz() -> void:
	var grid := VoxelGrid.new()
	grid.set_plot_tier(2)
	var cx: int = grid.width / 2 # 48 on Tier 2 (X = 0.0)
	grid.begin_bulk_edit()
	for y: int in range(6, 28):
		for x: int in range(cx - 16, cx + 16):
			grid.set_voxel(x, y, 48, VoxelPalettes.MAT_ARMORED_STEEL)
	grid.end_bulk_edit()

	var wall_front_z: float = grid.origin.z + 49.0 * grid.voxel_size
	var speed: float = 120.0 * grid.voxel_size
	var ball := VoxelTypes.BallState.new()
	ball.active = true
	ball.pos = Vector3(0.0, 6.5, wall_front_z + 1.5)
	ball.prev_pos = ball.pos
	ball.speed = speed
	ball.vel = Vector3(0.0, 0.0, -speed)

	var hit_brick: bool = false
	var tunneled: bool = false
	for _i: int in range(6):
		for ev: Dictionary in SweptPhysics.step_ball(ball, grid, 1.0 / 30.0):
			var t: String = str(ev.get("type", ""))
			if t == "brick_hit" or t == "brick_break":
				hit_brick = true
		if ball.pos.z < grid.origin.z + 48.0 * grid.voxel_size:
			tunneled = true
	_assert(hit_brick and not tunneled and ball.vel.z > 0.0,
		"Anti-tunneling (Tier 2 centered wall): 120 vox/s ball reflects cleanly without tunneling")

	# Forecourt outside-grid fat-ray DDA sweep (span_cells > 256) against thin 1-voxel wall
	grid.clear()
	grid.begin_bulk_edit()
	for y: int in range(4, 24):
		for x: int in range(cx - 14, cx + 14):
			grid.set_voxel(x, y, grid.depth - 20, VoxelPalettes.MAT_BEDROCK)
	grid.end_bulk_edit()
	var thin_z: float = grid.origin.z + float(grid.depth - 20) * grid.voxel_size
	var fast_b := VoxelTypes.BallState.new()
	fast_b.id = 0
	fast_b.active = true
	fast_b.pos = Vector3(0.0, 6.0, 5.5) # Strictly outside grid_max_z (-3.0 on Tier 2)
	fast_b.prev_pos = fast_b.pos
	fast_b.speed = 420.0
	fast_b.vel = Vector3(0.0, 0.0, -420.0) # Sweeps 21u (~45 cells, span > 256!) in 0.05s
	var dda_evs: Array[Dictionary] = SweptPhysics.step_balls([fast_b], grid, 0.05)
	var dda_hit: bool = false
	for ev: Dictionary in dda_evs:
		var t: String = str(ev.get("type", ""))
		if t == "brick_hit" or t == "brick_break":
			dda_hit = true
	_assert(dda_hit and fast_b.pos.z >= thin_z and fast_b.vel.z > 0.0,
		"Fat-ray DDA anti-tunneling: forecourt-outside-grid sweep hits 1-voxel wall without exhausting steps")

	# Min-Vz guard
	grid.clear()
	var lb := VoxelTypes.BallState.new()
	lb.active = true
	lb.pos = Vector3(grid.court_max.x - 0.6, 8.0, -20.0)
	lb.prev_pos = lb.pos
	lb.speed = 24.0
	lb.vel = Vector3(23.99, 0.0, -0.05)
	for _i: int in range(15):
		SweptPhysics.step_ball(lb, grid, DT)
	var min_vz: float = sin(deg_to_rad(15.0)) * lb.speed
	_assert(absf(lb.vel.z) >= min_vz - 0.05, "Min-Vz guard enforced (|vz|=%.2f >= %.2f)" % [absf(lb.vel.z), min_vz])


# ==============================================================================
# 13. Teardown Crater Hardness, Soot & Structural Collapse BFS
# ==============================================================================
func _test_teardown_crater_hardness_soot_and_collapse() -> void:
	var grid := VoxelGrid.new()
	grid.set_plot_tier(2)
	grid.begin_bulk_edit()
	grid.fill_box(0, 0, 0, grid.width - 1, 0, grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	grid.fill_box(22, 1, 40, 24, 8, 42, VoxelPalettes.MAT_TIMBER_OAK)
	grid.fill_box(34, 1, 40, 36, 8, 42, VoxelPalettes.MAT_TIMBER_OAK)
	grid.fill_box(22, 9, 40, 36, 11, 42, VoxelPalettes.MAT_BRICK_RED)
	grid.fill_box(48, 1, 40, 50, 10, 42, VoxelPalettes.MAT_STONE_MASONRY)
	grid.fill_box(10, 1, 40, 12, 3, 42, VoxelPalettes.MAT_TIMBER_OAK)
	grid.fill_box(10, 1, 48, 12, 3, 50, VoxelPalettes.MAT_REINFORCED)
	grid.end_bulk_edit()

	var res_soft: Dictionary = grid.carve_crater(grid.cell_to_world_center(Vector3i(11, 2, 41)), 2.5, 5.5, VoxelTypes.Element.NONE, 42)
	var res_hard: Dictionary = grid.carve_crater(grid.cell_to_world_center(Vector3i(11, 2, 49)), 2.5, 5.5, VoxelTypes.Element.NONE, 42)
	_assert(int(res_soft["destroyed_count"]) > int(res_hard["destroyed_count"]),
		"carve_crater respects mat_hardness (%d > %d)" % [int(res_soft["destroyed_count"]), int(res_hard["destroyed_count"])])

	var c1: Dictionary = grid.carve_crater(grid.cell_to_world_center(Vector3i(23, 3, 41)), 4.2, 16.0, VoxelTypes.Element.FIRE, 101)
	var c2: Dictionary = grid.carve_crater(grid.cell_to_world_center(Vector3i(35, 3, 41)), 4.2, 16.0, VoxelTypes.Element.FIRE, 202)
	_assert(int(c1["soot_count"]) > 0 or int(c2["soot_count"]) > 0, "carve_crater paints charred soot rim")
	_assert(grid.get_mat(23, 0, 41) == VoxelPalettes.MAT_BEDROCK, "carve_crater preserves y=0 BEDROCK immunity")

	var col_evs: Array[Dictionary] = grid.step_structural_collapse(0.10)
	var collapsed_voxels: int = 0
	var had_falling_body: bool = false
	for cev: Dictionary in col_evs:
		if str(cev.get("type", "")) == "collapse":
			collapsed_voxels += int(cev.get("count", 0))
			if bool(cev.get("is_falling_body", false)) and not (cev.get("mesh_arrays", []) as Array).is_empty():
				had_falling_body = true
	_assert(collapsed_voxels >= 60 and had_falling_body and grid.is_solid(49, 10, 41),
		"Structural collapse BFS detaches unsupported deck (%d vox) with Rust FallingBody mesh" % collapsed_voxels)


# ==============================================================================
# 14. Elements (Fire, Frost, Lightning) & 3 Synergistic Reactions
# ==============================================================================
func _test_elements_and_three_reactions() -> void:
	var grid := VoxelGrid.new()
	grid.set_plot_tier(2)
	var er := ElementalResolverScript.new()

	grid.begin_bulk_edit()
	grid.fill_box(20, 4, 40, 24, 4, 40, VoxelPalettes.MAT_TIMBER_OAK)
	grid.set_voxel(30, 4, 40, VoxelPalettes.MAT_FUEL_BARREL)
	grid.end_bulk_edit()
	er.apply_element_hit(grid, Vector3i(20, 4, 40), grid.cell_to_world_center(Vector3i(20, 4, 40)), VoxelTypes.Element.FIRE, false)
	var spread_seen: bool = false
	for _t: int in range(180):
		er.tick(grid, DT)
		if grid.get_elem_status(21, 4, 40) == VoxelTypes.ElemStatus.BURNING:
			spread_seen = true
	_assert(spread_seen and not grid.is_solid(20, 4, 40), "Fire spreads BURNING & DoT destroys voxel")

	var saw_exp: bool = false
	for ev: Dictionary in er.apply_element_hit(grid, Vector3i(30, 4, 40), grid.cell_to_world_center(Vector3i(30, 4, 40)), VoxelTypes.Element.FIRE, false):
		if str(ev.get("type", "")) == "explosion":
			saw_exp = true
	_assert(saw_exp and not grid.is_solid(30, 4, 40), "Fire instant-detonates EXPLOSIVE fuel barrel")

	grid.clear()
	er.clear()
	grid.set_voxel(20, 5, 40, VoxelPalettes.MAT_REINFORCED)
	grid.set_voxel(28, 6, 40, VoxelPalettes.MAT_TURRET)
	grid.set_voxel(36, 6, 40, VoxelPalettes.MAT_MAGMA_SLAG)
	er.apply_element_hit(grid, Vector3i(20, 5, 40), grid.cell_to_world_center(Vector3i(20, 5, 40)), VoxelTypes.Element.FROST, false)
	var fhit: Dictionary = grid.damage_cell(Vector3i(20, 5, 40), 1, false)
	_assert(int(fhit.get("hp_left", -1)) == 3, "Frost 2x brittle damage (5 HP -> 3 HP)")
	er.apply_element_hit(grid, Vector3i(28, 6, 40), grid.cell_to_world_center(Vector3i(28, 6, 40)), VoxelTypes.Element.FROST, false)
	_assert(er.is_cell_frozen(grid, grid.idx(28, 6, 40)), "Frost locks TURRET solid")
	er.apply_element_hit(grid, Vector3i(36, 6, 40), grid.cell_to_world_center(Vector3i(36, 6, 40)), VoxelTypes.Element.FROST, false)
	_assert(not grid.is_solid(36, 6, 40), "Frost hitting MAGMA_SLAG triggers Thermal Shock quench shatter")

	grid.clear()
	er.clear()
	grid.set_voxel(15, 6, 40, VoxelPalettes.MAT_REINFORCED)
	er.apply_element_hit(grid, Vector3i(15, 6, 40), grid.cell_to_world_center(Vector3i(15, 6, 40)), VoxelTypes.Element.FROST, false)
	var saw_ts: bool = false
	for ev: Dictionary in er.apply_element_hit(grid, Vector3i(15, 6, 40), grid.cell_to_world_center(Vector3i(15, 6, 40)), VoxelTypes.Element.FIRE, false):
		if str(ev.get("reaction", "")) == "THERMAL_SHOCK":
			saw_ts = true
	_assert(saw_ts, "Reaction 1: THERMAL_SHOCK (Fire + Frost)")

	grid.fill_box(28, 5, 39, 32, 7, 41, VoxelPalettes.MAT_BRICK_RED)
	er.apply_element_hit(grid, Vector3i(30, 6, 40), grid.cell_to_world_center(Vector3i(30, 6, 40)), VoxelTypes.Element.LIGHTNING, false)
	var saw_ov: bool = false
	for ev: Dictionary in er.apply_element_hit(grid, Vector3i(30, 6, 40), grid.cell_to_world_center(Vector3i(30, 6, 40)), VoxelTypes.Element.FIRE, false):
		if str(ev.get("reaction", "")) == "OVERLOAD":
			saw_ov = true
	_assert(saw_ov, "Reaction 2: OVERLOAD (Fire + Lightning)")

	grid.fill_box_grouped(42, 6, 40, 46, 6, 40, VoxelPalettes.MAT_HOLO_BARRIER, 1, true)
	er.apply_element_hit(grid, Vector3i(42, 6, 40), grid.cell_to_world_center(Vector3i(42, 6, 40)), VoxelTypes.Element.LIGHTNING, false)
	var saw_sc: bool = false
	for ev: Dictionary in er.apply_element_hit(grid, Vector3i(42, 6, 40), grid.cell_to_world_center(Vector3i(42, 6, 40)), VoxelTypes.Element.FROST, false):
		if str(ev.get("reaction", "")) == "SUPERCONDUCT":
			saw_sc = true
	_assert(saw_sc and (grid.get_flags(45, 6, 40) & VoxelTypes.FLAG_SHIELDED) == 0,
		"Reaction 3: SUPERCONDUCT (Frost + Lightning) strips linked shields")


# ==============================================================================
# 15. Tactical Bricks (Shield Gen, Vault Lock, Turret + Parry)
# ==============================================================================
func _test_tactical_bricks_multiball_turret_and_parry() -> void:
	var grid := VoxelGrid.new()
	grid.set_plot_tier(2)
	grid.fill_box_grouped(20, 6, 40, 20, 6, 40, VoxelPalettes.MAT_SHIELD_GEN_A, 1, false)
	grid.fill_box_grouped(24, 6, 40, 25, 6, 40, VoxelPalettes.MAT_HOLO_BARRIER, 1, true)
	_assert(bool(grid.damage_cell(Vector3i(24, 6, 40), 1, false).get("shielded", false)), "Shielded brick deflects normal hit")
	grid.damage_cell(Vector3i(20, 6, 40), 10, false)
	_assert((grid.get_flags(24, 6, 40) & VoxelTypes.FLAG_SHIELDED) == 0, "Breaking SHIELD_GEN drops linked shields")

	grid.fill_box_grouped(30, 6, 40, 30, 6, 40, VoxelPalettes.MAT_LOCK_NODE, 2, false)
	grid.fill_box_grouped(34, 6, 40, 35, 7, 40, VoxelPalettes.MAT_VAULT_GATE, 2, false)
	_assert(bool(grid.damage_cell(Vector3i(34, 6, 40), 50, false).get("indestructible", false)), "VAULT_GATE resists hits while locked")
	grid.damage_cell(Vector3i(30, 6, 40), 10, false)
	_assert(not grid.is_solid(34, 6, 40), "Breaking LOCK_NODE unlocks & shatters VAULT_GATE")

	var sim := GameSim.new()
	sim.load_incremental_stage(0, 0, 1, false)
	sim.launch_serve()
	sim.grid.clear()
	sim.grid.fill_box(0, 0, 0, sim.grid.width - 1, 0, sim.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim.grid.set_voxel(10, 1, 20, VoxelPalettes.MAT_CORE_MAGENTA)
	sim.load_incremental_stage(0, 2, 1, false); sim.launch_serve(); sim.grid.clear(); sim.grid.fill_box(0, 0, 0, sim.grid.width - 1, 0, sim.grid.depth - 1, VoxelPalettes.MAT_BEDROCK); sim.grid.set_voxel(10, 1, 20, VoxelPalettes.MAT_CORE_MAGENTA)
	sim.grid.set_voxel(sim.grid.width / 2, 8, 50, VoxelPalettes.MAT_TURRET)
	var saw_tfire: bool = false
	for _i: int in range(360):
		for ev: Dictionary in sim.step(DT):
			if str(ev.get("type", "")) == "turret_fire":
				saw_tfire = true
		if saw_tfire:
			break
	_assert(saw_tfire, "Adversarial Turret telegraphs & fires HazardOrb")

	var hz: VoxelTypes.HazardOrbState = sim.hazards[0]
	var sc: Vector3 = sim.player.get_strike_center()
	hz.active = true
	hz.parried = false
	hz.pos = sc + Vector3(0.0, 0.0, -0.3)
	hz.prev_pos = hz.pos - Vector3(0.0, 0.0, 0.2)
	hz.vel = Vector3(0.0, 0.0, 11.5)
	hz.life = 4.0
	sim.weapon_solver.reset()
	sim.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	sim.weapon_solver.phase_timer = sim.weapon.active_time
	var score_before: int = sim.score
	var saw_parry: bool = false
	for ev: Dictionary in sim.step(DT):
		if str(ev.get("type", "")) == "hazard_parried":
			saw_parry = true
	_assert(saw_parry and hz.parried and sim.score >= score_before + GameSim.PARRY_HAZARD_BONUS,
		"Fireball Counter-Parry reflects HazardOrb & awards bonus")


# ==============================================================================
# ==============================================================================
# 16. Milestone 3: Back-Line Helpers, Strict Combo, Echo Clones, Fly-By Lightning & Poison
# ==============================================================================
func _test_milestone3_backline_combo_clones_flyby_and_poison() -> void:
	var sim := GameSim.new()
	sim.start_new_run()
	sim.economy.scrap = 1e18
	sim.economy.run_scrap = 1e18
	sim.economy.lifetime_scrap = 1e18
	sim.economy.add_core_shards(500)
	sim.economy.record_stage_clear(2, 0) # Unlock Elemental Essence
	sim.economy.ledger.grant_raw("essence", 1e9, "test")

	sim.try_buy_upgrade("crew_rookie_batter", 2)
	sim.try_buy_upgrade("crew_pro_slugger", 1)
	sim.try_buy_upgrade("crew_pyro_pitcher", 1)
	sim.try_buy_upgrade("crew_cryo_gunner", 1)
	sim.try_buy_upgrade("crew_tesla_coil", 1)
	sim.try_buy_upgrade("upg_echo_clone", 2)
	sim.try_buy_upgrade("elem_poison_unlock", 1)
	sim.try_buy_upgrade("elem_poison_corrosion", 3)

	# 1. Back-line helper positioning strictly behind player's forecourt batting zone
	var pspec := VoxelTypes.PlotTierSpec.for_tier(sim.plot_tier)
	var min_helper_z: float = pspec.player_max_z + BalanceConfigScript.BACKLINE_HELPER_Z_OFFSET - 0.05
	var all_behind: bool = true
	var checked_helpers: int = 0
	for w: VoxelTypes.CrewMemberState in sim.workers.crew:
		if not w.active:
			continue
		if (
			w.unit_type == VoxelTypes.CrewUnitId.ROOKIE_BATTER
			or w.unit_type == VoxelTypes.CrewUnitId.PRO_SLUGGER
			or w.unit_type == VoxelTypes.CrewUnitId.PYRO_PITCHER
			or w.unit_type == VoxelTypes.CrewUnitId.CRYO_GUNNER
			or w.unit_type == VoxelTypes.CrewUnitId.TESLA_COIL
		):
			checked_helpers += 1
			if w.pos.z < min_helper_z:
				all_behind = false
	_assert(checked_helpers >= 5 and all_behind,
		"M3 Back-Line Helpers: all %d batting/elemental helpers stationed behind player (z >= %.2f)" % [checked_helpers, min_helper_z])

	# 2. Strict combo reset on player miss EVEN when back-line helper catches & saves ball,
	#    and helper returns NEVER increment or sustain player combo!
	sim.phase = VoxelTypes.GamePhase.PLAYING
	sim.combo = 12
	var b0 := sim.balls[0]
	b0.active = true
	b0.missed_by_player = false
	b0.last_hit_source = "player"
	var miss_z: float = minf(sim.player.state.pos.z + WorkerSimScript.DIVE_SAVE_Z_OFFSET, pspec.player_max_z + 0.35)
	b0.pos = Vector3(sim.player.state.pos.x + 1.5, 2.0, miss_z + 0.6)
	b0.prev_pos = b0.pos - Vector3(0.0, 0.0, 0.2)
	b0.vel = Vector3(0.0, 0.0, 14.0)
	b0.speed = 14.0
	for w: VoxelTypes.CrewMemberState in sim.workers.crew:
		if w.active and (w.unit_type == VoxelTypes.CrewUnitId.ROOKIE_BATTER or w.unit_type == VoxelTypes.CrewUnitId.PRO_SLUGGER):
			w.swing_timer = 0.0
			w.pos = Vector3(b0.pos.x, VoxelTypes.APRON_GROUND_Y, b0.pos.z + 0.55)
	var miss_evs: Array[Dictionary] = sim.step(DT)
	var saw_combo_break: bool = false
	var saw_worker_save: bool = false
	for ev: Dictionary in miss_evs:
		if str(ev.get("type", "")) == "combo_break" and int(ev.get("prev_combo", 0)) == 12:
			saw_combo_break = true
		elif str(ev.get("type", "")) == "worker_hit":
			saw_worker_save = true
	_assert(saw_combo_break and saw_worker_save and sim.combo == 0 and b0.last_hit_source == "crew",
		"M3 Strict Combo Reset: player miss resets combo=0 (combo_break) even when back-line helper saves ball")

	# Verify crew-shot voxel break does NOT increment player combo
	sim.combo = 5
	var crew_brick := Vector3i(sim.grid.width / 2, 4, 48)
	sim.grid.set_voxel(crew_brick.x, crew_brick.y, crew_brick.z, VoxelPalettes.MAT_GLASS)
	b0.active = true
	b0.last_hit_source = "crew"
	b0.worker_shot = true
	b0.pos = sim.grid.cell_to_world_center(crew_brick) + Vector3(0.0, 0.0, 0.6)
	b0.prev_pos = b0.pos
	b0.vel = Vector3(0.0, 0.0, -24.0)
	b0.speed = 24.0
	for _i: int in range(6):
		sim.step(DT)
	_assert(sim.combo == 5, "M3 Player-Only Combo: crew ball brick break does NOT increment combo (combo=%d)" % sim.combo)

	# 3. Echo Clone deploy, intercept protecting combo without inflating it, cooldown & cap
	sim.combo = 7
	var clone_pos := Vector3(-4.0, BalanceConfigScript.APRON_GROUND_Y, 1.0)
	var dep_ok: bool = sim.deploy_echo_clone(clone_pos)
	var dep_cd_blocked: bool = sim.deploy_echo_clone(clone_pos)
	var cstate: Dictionary = sim.get_echo_clone_state()
	_assert(
		dep_ok and not dep_cd_blocked and bool(cstate["unlocked"])
		and int(cstate["active_count"]) == 1 and float(cstate["cooldown"]) > 0.0,
		"M3 Echo Clone: deploys cleanly, enforces cooldown & reports live state"
	)

	var cb := sim.balls[1]
	cb.active = true
	cb.missed_by_player = false
	cb.pos = Vector3(clone_pos.x, clone_pos.y + 1.2, clone_pos.z - 0.5)
	cb.prev_pos = cb.pos - Vector3(0.0, 0.0, 0.2)
	cb.vel = Vector3(0.0, 0.0, 15.0)
	cb.speed = 15.0
	var clone_evs: Array[Dictionary] = sim.step(DT)
	var saw_clone_swing: bool = false
	for ev: Dictionary in clone_evs:
		if str(ev.get("type", "")) == "echo_clone_swing":
			saw_clone_swing = true
	_assert(saw_clone_swing and cb.vel.z < 0.0 and cb.last_hit_source == "clone" and sim.combo == 7,
		"M3 Echo Clone: intercepts returning ball before miss, protects combo (7) without inflating it")

	# 4. Fly-By Lightning Shock (HIT_LIGHTNING_FLYBY = 6 in Rust & GDScript fallback)
	var fgrid := VoxelGrid.new()
	fgrid.set_plot_tier(2)
	var fcx: int = fgrid.width / 2
	fgrid.begin_bulk_edit()
	fgrid.fill_box(0, 0, 0, fgrid.width - 1, 0, fgrid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	# Place target pillar offset ~1.0u laterally (within 1.85u flyby radius, clear of direct ball collision!)
	fgrid.fill_box(fcx + 2, 5, 42, fcx + 3, 9, 44, VoxelPalettes.MAT_REINFORCED)
	fgrid.end_bulk_edit()
	var lb := VoxelTypes.BallState.new()
	lb.id = 3
	lb.active = true
	lb.element = BalanceConfigScript.ELEM_LIGHTNING
	lb.elem_charges = 5
	lb.pos = fgrid.cell_to_world_center(Vector3i(fcx, 7, 46))
	lb.prev_pos = lb.pos
	lb.vel = Vector3(0.0, 0.0, -24.0)
	lb.speed = 24.0
	var saw_rust_flyby: bool = false
	for _i: int in range(12):
		for ev: Dictionary in SweptPhysics.step_balls([lb], fgrid, DT):
			if str(ev.get("type", "")) == "lightning_flyby":
				saw_rust_flyby = true
	_assert(saw_rust_flyby, "M3 Fly-By Lightning (Rust HIT_LIGHTNING_FLYBY=6): emits in-flight shock arc on grazing pass")

	# Verify GDScript fallback fly-by parity
	lb.pos = fgrid.cell_to_world_center(Vector3i(fcx, 7, 46))
	lb.prev_pos = lb.pos
	lb.vel = Vector3(0.0, 0.0, -24.0)
	lb.flyby_cooldown = 0.0
	var saw_gd_flyby: bool = false
	for _i: int in range(12):
		for ev: Dictionary in SweptPhysics.step_ball(lb, fgrid, DT):
			if str(ev.get("type", "")) == "lightning_flyby":
				saw_gd_flyby = true
	_assert(saw_gd_flyby, "M3 Fly-By Lightning (GDScript fallback): emits in-flight shock arc parity")

	# 5. Poison Element (ELEM_POISON=4): selection gate, splash, corrosion DoT & 3 reactions
	var sim_p := GameSim.new()
	sim_p.start_new_run()
	_assert(not sim_p.request_select_element(BalanceConfigScript.ELEM_POISON),
		"M3 Poison: manual selection blocked until elem_poison_unlock purchased")
	sim_p.economy.scrap = 1e12
	sim_p.economy.record_stage_clear(2, 0)
	sim_p.economy.ledger.grant_raw("essence", 1e6, "test")
	sim_p.try_buy_upgrade("elem_poison_unlock", 1)
	_assert(sim_p.request_select_element(BalanceConfigScript.ELEM_POISON) and sim_p.player.state.bat_element == BalanceConfigScript.ELEM_POISON,
		"M3 Poison: unlocks & selects ELEM_POISON=4 on player bat")

	var pgrid := VoxelGrid.new()
	pgrid.set_plot_tier(2)
	pgrid.begin_bulk_edit()
	pgrid.fill_box(0, 0, 0, pgrid.width - 1, 0, pgrid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	pgrid.fill_box(20, 4, 40, 22, 6, 42, VoxelPalettes.MAT_BRICK_RED)
	pgrid.set_voxel(32, 5, 40, VoxelPalettes.MAT_REINFORCED)
	pgrid.set_voxel(38, 5, 40, VoxelPalettes.MAT_REINFORCED)
	pgrid.set_voxel(44, 5, 40, VoxelPalettes.MAT_REINFORCED)
	pgrid.end_bulk_edit()

	var infected: int = pgrid.apply_poison_splash(21, 5, 41, 2.5, 4.0, 6.0)
	_assert(infected > 0 and pgrid.is_cell_poisoned(21, 5, 41), "M3 Poison: apply_poison_splash infects target cluster (%d cells)" % infected)
	var corroded_breaks: int = 0
	for _t: int in range(180):
		for pev: Dictionary in pgrid.step_poison_corrosion(DT):
			if str(pev.get("type", "")) == "poison_corrode_break" or str(pev.get("type", "")) == "brick_break":
				corroded_breaks += 1
	_assert(corroded_breaks > 0 and not pgrid.is_solid(21, 5, 41),
		"M3 Poison: step_poison_corrosion DoT destroys corroded voxels (%d breaks)" % corroded_breaks)

	# Cross-element Poison reactions: TOXIC_IGNITION, ACID_ARC, CRYO_BLIGHT
	pgrid.apply_poison_splash(32, 5, 40, 1.0, 2.0, 6.0)
	var r_tox: Dictionary = pgrid.apply_ball_impact(Vector3i(32, 5, 40), pgrid.cell_to_world_center(Vector3i(32, 5, 40)), 1, false, BalanceConfigScript.ELEM_FIRE, false)
	pgrid.apply_poison_splash(38, 5, 40, 1.0, 2.0, 6.0)
	var r_acid: Dictionary = pgrid.apply_ball_impact(Vector3i(38, 5, 40), pgrid.cell_to_world_center(Vector3i(38, 5, 40)), 1, false, BalanceConfigScript.ELEM_LIGHTNING, false)
	pgrid.apply_poison_splash(44, 5, 40, 1.0, 2.0, 6.0)
	var r_cryo: Dictionary = pgrid.apply_ball_impact(Vector3i(44, 5, 40), pgrid.cell_to_world_center(Vector3i(44, 5, 40)), 1, false, BalanceConfigScript.ELEM_FROST, false)
	var saw_tox: bool = str((r_tox.get("poison_reaction", {}) as Dictionary).get("reaction", "")) == "TOXIC_IGNITION"
	var saw_acid: bool = str((r_acid.get("poison_reaction", {}) as Dictionary).get("reaction", "")) == "ACID_ARC"
	var saw_cryo: bool = str((r_cryo.get("poison_reaction", {}) as Dictionary).get("reaction", "")) == "CRYO_BLIGHT"
	_assert(saw_tox and saw_acid and saw_cryo,
		"M3 Poison Reactions: TOXIC_IGNITION=%s, ACID_ARC=%s, CRYO_BLIGHT=%s" % [str(saw_tox), str(saw_acid), str(saw_cryo)])


# ==============================================================================
# 16b. Void Element (ELEM_VOID=5): gate, gravity wells, crush, implosion, reactions
# ==============================================================================
func _test_void_element_gravity_wells() -> void:
	_assert(VoxelTypes.Element.VOID == 5 and BalanceConfigScript.ELEM_VOID == 5 and VoxelTypes.Element.VOID != VoxelTypes.Element.POISON,
		"Void: Element.VOID has its own id (5) and no longer aliases POISON")

	# 1. Selection gate & Event Horizon Lens ranks
	var sim_v := GameSim.new()
	sim_v.start_new_run()
	_assert(not sim_v.request_select_element(BalanceConfigScript.ELEM_VOID),
		"Void: manual selection blocked until elem_void_unlock purchased")
	sim_v.economy.scrap = 1e12
	sim_v.economy.record_stage_clear(2, 0)
	sim_v.economy.add_core_shards(500)
	sim_v.economy.evaluate_currency_unlocks()
	sim_v.economy.ledger.grant_raw("essence", 1e6, "test")
	sim_v.try_buy_upgrade("elem_void_unlock", 1)
	_assert(sim_v.economy.is_void_unlocked() and sim_v.request_select_element(BalanceConfigScript.ELEM_VOID)
		and sim_v.player.state.bat_element == BalanceConfigScript.ELEM_VOID,
		"Void: elem_void_unlock unlocks & selects ELEM_VOID=5 on player bat")
	sim_v.try_buy_upgrade("elem_void_gravity", 2)
	var p0: Dictionary = BalanceConfigScript.void_well_params(0)
	var p2: Dictionary = BalanceConfigScript.void_well_params(sim_v.economy.get_void_gravity_rank())
	_assert(sim_v.economy.get_void_gravity_rank() == 2 and float(p2["pull"]) > float(p0["pull"])
		and float(p2["duration"]) > float(p0["duration"]) and float(p2["implode_radius"]) > float(p0["implode_radius"]),
		"Void: Event Horizon Lens rank 2 boosts pull, lifetime & implosion radius (not a dead upgrade)")

	# 2. Ball steering: outbound balls bend toward the core, returning balls are untouched
	var sg: Dictionary = _make_void_test_grid()
	var vgrid: VoxelGrid = sg["grid"]
	var center_cell: Vector3i = sg["cell"]
	var center: Vector3 = vgrid.cell_to_world_center(center_cell)
	var wells := VoidWellSystemScript.new()
	var spawn_evs: Array[Dictionary] = wells.spawn(vgrid, center, center_cell, 0)
	_assert(wells.get_active_count() == 1 and not spawn_evs.is_empty() and str(spawn_evs[0].get("type", "")) == "void_well_spawn",
		"Void: impact opens a gravity well (void_well_spawn)")
	var balls: Array[VoxelTypes.BallState] = []
	var b_out := VoxelTypes.BallState.new()
	b_out.active = true
	b_out.pos = center + Vector3(2.0, 0.0, 1.0)
	b_out.vel = Vector3(0.0, 0.0, -24.0)
	var b_ret := VoxelTypes.BallState.new()
	b_ret.active = true
	b_ret.pos = center + Vector3(-2.0, 0.0, 1.0)
	b_ret.vel = Vector3(0.0, 2.0, 16.0)
	balls.append(b_out)
	balls.append(b_ret)
	var ret_before: Vector3 = b_ret.vel
	wells.step(vgrid, balls, DT)
	_assert(b_out.vel.x < -0.01 and b_out.vel.z < 0.0 and absf(b_out.vel.length() - 24.0) < 0.05,
		"Void: outbound ball inside the well bends toward the core with speed preserved (vx=%.3f, |v|=%.2f)" % [b_out.vel.x, b_out.vel.length()])
	_assert(b_ret.vel == ret_before, "Void: returning balls are never pulled (player return path untouched)")

	# 3. Crush DoT + implosion crater
	var res_a: Dictionary = _run_void_scenario(VoxelTypes.ElemStatus.NONE)
	_assert(int(res_a["crush_breaks"]) > 0, "Void: well crushes nearby voxels over time (%d crushed)" % int(res_a["crush_breaks"]))
	_assert(int(res_a["implode_destroyed"]) > 0 and int(res_a["active_after"]) == 0,
		"Void: well implodes into a crater on expiry (%d voxels) and frees its slot" % int(res_a["implode_destroyed"]))
	_assert(int(res_a["solid_after"]) < int(res_a["solid_before"]), "Void: grid loses solid voxels to crush + implosion")

	# 4. Determinism: identical scenario -> identical results
	var res_b: Dictionary = _run_void_scenario(VoxelTypes.ElemStatus.NONE)
	_assert(res_a == res_b, "Void: identical scenarios produce identical crush/implosion results (deterministic)")

	# 5. Four Void reactions
	var r_fire: Dictionary = _run_void_scenario(VoxelTypes.ElemStatus.BURNING)
	_assert(str(r_fire["reaction"]) == "SUPERNOVA" and float(r_fire["implode_time"]) <= 0.4 and int(r_fire["implode_element"]) == VoxelTypes.Element.FIRE,
		"Void Reaction SUPERNOVA: Fire-primed well implodes almost instantly as Fire (t=%.2fs)" % float(r_fire["implode_time"]))
	_assert(int(r_fire["implode_destroyed"]) > int(res_a["implode_destroyed"]),
		"Void Reaction SUPERNOVA: bigger implosion than a plain well (%d > %d)" % [int(r_fire["implode_destroyed"]), int(res_a["implode_destroyed"])])
	var r_frost: Dictionary = _run_void_scenario(VoxelTypes.ElemStatus.FROZEN)
	_assert(str(r_frost["reaction"]) == "SHATTER_POINT", "Void Reaction SHATTER_POINT: Frost-primed well shatters frozen voxels")
	var r_shock: Dictionary = _run_void_scenario(VoxelTypes.ElemStatus.SHOCKED)
	_assert(str(r_shock["reaction"]) == "EVENT_HORIZON" and float(r_shock["radius"]) > float(res_a["radius"])
		and float(r_shock["implode_time"]) > float(res_a["implode_time"]),
		"Void Reaction EVENT_HORIZON: Lightning-primed well grows wider & lasts longer")
	var r_psn: Dictionary = _run_void_scenario(VoxelTypes.ElemStatus.POISONED)
	_assert(str(r_psn["reaction"]) == "ACID_VORTEX" and int(r_psn["poison_cells"]) > 0,
		"Void Reaction ACID_VORTEX: Poison-primed well spreads acid (%d cells)" % int(r_psn["poison_cells"]))

	# 6. Merge & slot cap
	var sg2: Dictionary = _make_void_test_grid()
	var g2: VoxelGrid = sg2["grid"]
	var w2 := VoidWellSystemScript.new()
	var c2: Vector3i = sg2["cell"]
	w2.spawn(g2, g2.cell_to_world_center(c2), c2, 0)
	var merge_evs: Array[Dictionary] = w2.spawn(g2, g2.cell_to_world_center(c2), c2, 0)
	_assert(w2.get_active_count() == 1 and str(merge_evs[0].get("type", "")) == "void_well_merge" and int(merge_evs[0].get("stacks", 0)) == 2,
		"Void: a second hit on the same spot reinforces the well (2 stacks) instead of stacking wells")
	var displaced_implode: bool = false
	for k: int in range(1, 5):
		var ck := Vector3i(c2.x + k * 5, c2.y, c2.z + k * 3)
		for e: Dictionary in w2.spawn(g2, g2.cell_to_world_center(ck), ck, 0):
			if str(e.get("type", "")) == "void_implode":
				displaced_implode = true
	_assert(w2.get_active_count() == BalanceConfigScript.VOID_MAX_WELLS and displaced_implode,
		"Void: active wells capped at %d; the displaced well implodes instead of vanishing" % BalanceConfigScript.VOID_MAX_WELLS)

	# 7. GameSim integration: Void hit spawns a well, implosion pays Scrap, stage load clears wells
	var hit_cell := Vector3i(sim_v.grid.width / 2, 4, sim_v.grid.depth / 2)
	var out_evs: Array[Dictionary] = []
	sim_v._handle_special_brick_impact({
		"cell": hit_cell,
		"pos": sim_v.grid.cell_to_world_center(hit_cell),
		"kind": VoxelTypes.BrickKind.STANDARD,
		"mat_id": 0,
		"ball_id": 0,
		"element": BalanceConfigScript.ELEM_VOID,
	}, false, out_evs)
	var saw_spawn: bool = false
	for e: Dictionary in out_evs:
		if str(e.get("type", "")) == "void_well_spawn":
			saw_spawn = true
	_assert(saw_spawn and sim_v.void_wells.get_active_count() == 1, "Void: GameSim routes Void ball impacts into VoidWellSystem")
	var pay_in: Array[Dictionary] = [{"type": "void_implode", "pos": Vector3.ZERO, "destroyed_count": 30, "score_add": 300}]
	var pay_evs: Array[Dictionary] = []
	sim_v._ingest_secondary_events(pay_in, pay_evs, true)
	_assert(not pay_evs.is_empty() and float(pay_evs[0].get("scrap_add", 0.0)) > 0.0,
		"Void: implosion events award Scrap through the standard ingest path")
	sim_v.load_incremental_stage(0, 0, 1, false)
	_assert(sim_v.void_wells.get_active_count() == 0, "Void: loading a stage clears all active wells")


func _make_void_test_grid() -> Dictionary:
	var g := VoxelGrid.new()
	g.set_plot_tier(2)
	g.begin_bulk_edit()
	g.fill_box(0, 0, 0, g.width - 1, 0, g.depth - 1, VoxelPalettes.MAT_BEDROCK)
	g.fill_box(10, 1, 24, 34, 12, 52, VoxelPalettes.MAT_BRICK_RED)
	g.end_bulk_edit()
	return {"grid": g, "cell": Vector3i(22, 6, 38)}


func _run_void_scenario(prime_status: int) -> Dictionary:
	var sg: Dictionary = _make_void_test_grid()
	var g: VoxelGrid = sg["grid"]
	var c: Vector3i = sg["cell"]
	if prime_status == VoxelTypes.ElemStatus.FROZEN:
		for off: Vector3i in [Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1)]:
			g.set_elem_status(c.x + off.x, c.y + off.y, c.z + off.z, prime_status, 5.0)
	elif prime_status != VoxelTypes.ElemStatus.NONE:
		g.set_elem_status(c.x, c.y, c.z, prime_status, 5.0)
	var solid_before: int = g.solid_count
	var wells := VoidWellSystemScript.new()
	var no_balls: Array[VoxelTypes.BallState] = []
	var out: Dictionary = {
		"reaction": "", "radius": 0.0, "crush_breaks": 0, "implode_destroyed": 0,
		"implode_time": -1.0, "implode_element": -1, "poison_cells": 0,
		"solid_before": solid_before, "solid_after": 0, "active_after": 0,
	}
	var evs: Array[Dictionary] = wells.spawn(g, g.cell_to_world_center(c), c, 0)
	out["poison_cells"] = g.get_active_poison_count()
	var t: float = 0.0
	var max_ticks: int = int(6.0 / DT)
	for tick: int in range(max_ticks + 1):
		for e: Dictionary in evs:
			match str(e.get("type", "")):
				"void_well_spawn":
					out["radius"] = float(e["radius"])
				"reaction":
					out["reaction"] = str(e["reaction"])
					out["radius"] = float(e.get("radius", out["radius"]))
				"void_crush_break":
					out["crush_breaks"] = int(out["crush_breaks"]) + 1
				"void_implode":
					out["implode_destroyed"] = int(e["destroyed_count"])
					out["implode_time"] = snappedf(t, 0.0001)
					out["implode_element"] = int(e["element"])
		if wells.get_active_count() == 0:
			break
		evs = wells.step(g, no_balls, DT)
		t += DT
	out["solid_after"] = g.solid_count
	out["active_after"] = wells.get_active_count()
	return out


# ==============================================================================
# 17. Demolition Contracts Section 6 Full Edge-Case Matrix
# ==============================================================================
func _test_demolition_contracts_section6_matrix() -> void:
	# (1) Final-tick parry on last turret counts BEFORE on_tick_end_check_eligibility()
	var cs := ContractStateScript.new()
	cs.begin_stage_attempt(1, 2002, {
		"has_live_turret": true, "turret_fired_seen": true, "has_parry": true,
		"fire_unlocked": false, "frost_unlocked": false, "called_shot_target": {},
	})
	_assert(cs.status == ContractStateScript.STATUS_OFFERED and cs.accept_offer("return_to_sender"),
		"Contracts (1a): Return to Sender offered & accepted on turret stage after fire")
	var obs1: Dictionary = cs.observe_event({"type": "hazard_parried", "source": "player"})
	var obs2: Dictionary = cs.observe_event({"type": "hazard_parried", "source": "player"}) # (2) Second parry in same tick
	var elig_after: Dictionary = cs.on_tick_end_check_eligibility(false, false) # Last turret destroyed same tick!
	_assert(
		bool(obs1["completed"]) and not bool(obs2["changed"])
		and cs.progress == 1 and cs.status == ContractStateScript.STATUS_COMPLETED_PENDING_CLEAR
		and not bool(elig_after["changed"]),
		"Contracts (1b & 2): Final-tick parry survives last-turret removal & 2nd parry counts strictly once"
	)

	# (3) Settlement pays exact floor(clear_scrap * 0.10), blocks duplicate settlement, never inflates Shards/Relics
	var set1: Dictionary = cs.settle_on_stage_clear(12345.9)
	var set2: Dictionary = cs.settle_on_stage_clear(12345.9)
	_assert(
		bool(set1["settled"]) and is_equal_approx(float(set1["bonus_scrap"]), 1234.0)
		and not bool(set2["settled"]) and is_equal_approx(float(set2["bonus_scrap"]), 0.0),
		"Contracts (3a): settle_on_stage_clear pays exact floor(clear*0.10)=1234 once & blocks duplicate"
	)

	var econ := EconomyStateScript.new()
	econ.rally_fever = 10.0 # High global multipliers MUST NOT double-multiply contract bonus!
	econ.activate_frenzy(VoxelTypes.FrenzyType.DEMOLITION_FRENZY, 30.0)
	var shards_before: int = econ.core_shards
	var relics_before: int = econ.relics
	var credited: float = econ.add_contract_bonus_scrap(1234.0)
	_assert(
		is_equal_approx(credited, 1234.0) and is_equal_approx(econ.scrap, 1234.0)
		and is_equal_approx(float(econ.ledger.get_account("scrap").source_breakdown.get("contracts", 0.0)), 1234.0)
		and econ.core_shards == shards_before and econ.relics == relics_before,
		"Contracts (3b): add_contract_bonus_scrap credits exact raw bonus under 'contracts' with 0 double-mult / 0 Shard-Relic inflation"
	)

	# (4) Destroyed turret dismisses unaccepted offer & marks accepted unavailable without forcing restart
	var cs4 := ContractStateScript.new()
	cs4.begin_stage_attempt(1, 2002, {
		"has_live_turret": true, "turret_fired_seen": true, "has_parry": true,
		"fire_unlocked": false, "frost_unlocked": false, "called_shot_target": {},
	})
	cs4.on_tick_end_check_eligibility(false, false)
	_assert(cs4.status == ContractStateScript.STATUS_NONE, "Contracts (4a): destroying last turret dismisses unaccepted return_to_sender offer")
	cs4.begin_stage_attempt(1, 2003, {
		"has_live_turret": true, "turret_fired_seen": true, "has_parry": true,
		"fire_unlocked": false, "frost_unlocked": false, "called_shot_target": {},
	})
	cs4.accept_offer("return_to_sender")
	cs4.on_tick_end_check_eligibility(false, false)
	_assert(cs4.status == ContractStateScript.STATUS_UNAVAILABLE, "Contracts (4b): destroying last turret marks accepted contract unavailable")

	# (5) No-turret stage NEVER offers return_to_sender
	var cs5 := ContractStateScript.new()
	cs5.begin_stage_attempt(0, 1001, {
		"has_live_turret": false, "turret_fired_seen": true, "has_parry": true,
		"fire_unlocked": false, "frost_unlocked": false, "called_shot_target": {},
	})
	_assert(cs5.status == ContractStateScript.STATUS_NONE and cs5.offers.is_empty(),
		"Contracts (5): no-turret stage never offers return_to_sender")

	# (6) Reload cancels unfinished objective while preserving completed career totals
	var snap_ser: Dictionary = cs.serialize()
	cs.begin_stage_attempt(2, 3003, {
		"has_live_turret": true, "turret_fired_seen": true, "has_parry": true,
		"fire_unlocked": true, "frost_unlocked": true, "called_shot_target": {},
	})
	cs.accept_offer("return_to_sender")
	var ser_mid: Dictionary = cs.serialize()
	var cs_reloaded := ContractStateScript.new()
	cs_reloaded.deserialize(ser_mid)
	_assert(
		cs_reloaded.status == ContractStateScript.STATUS_NONE
		and cs_reloaded.lifetime_completed == 1
		and is_equal_approx(cs_reloaded.lifetime_bonus_scrap, 1234.0)
		and snap_ser.has("settled_attempt_ids"),
		"Contracts (6): reload cancels unfinished objective while preserving completed totals & settled history"
	)

	# (7) Farm repeats cap at 1 payout per attempt
	cs_reloaded.begin_stage_attempt(1, 2002, {
		"has_live_turret": true, "turret_fired_seen": true, "has_parry": true,
		"fire_unlocked": false, "frost_unlocked": false, "called_shot_target": {},
	})
	cs_reloaded.accept_offer("return_to_sender")
	cs_reloaded.observe_event({"type": "hazard_parried", "source": "player"})
	var farm_set1: Dictionary = cs_reloaded.settle_on_stage_clear(2000.0)
	var farm_set2: Dictionary = cs_reloaded.settle_on_stage_clear(2000.0)
	_assert(bool(farm_set1["settled"]) and not bool(farm_set2["settled"]),
		"Contracts (7): farm attempt pays once & caps at 1 payout per attempt")

	# (8) Plot expansion & ascension clear stale targets/offers on live GameSim
	var sim_rst := GameSim.new()
	sim_rst.start_new_run()
	sim_rst.economy.scrap = 1e14
	sim_rst.economy.run_scrap = 1e14
	sim_rst.economy.lifetime_scrap = 1e14
	sim_rst.economy.add_core_shards(100)
	sim_rst.accept_contract()
	sim_rst.try_buy_upgrade("exp_plot_tier_1", 1)
	_assert(sim_rst.contracts.status != ContractStateScript.STATUS_ACCEPTED,
		"Contracts (8a): Plot Tier expansion clears prior accepted attempt cleanly")
	sim_rst.accept_contract()
	sim_rst.request_ascension()
	_assert(sim_rst.contracts.status != ContractStateScript.STATUS_ACCEPTED,
		"Contracts (8b): Ascension clears prior accepted attempt cleanly")

	# (9) Feature kill switch contracts_enabled=false leaves stage-clear path 100% intact
	var sim_off := GameSim.new()
	sim_off.economy.contracts_enabled = false
	sim_off.start_new_run()
	sim_off.launch_serve()
	_assert(sim_off.contracts.status == ContractStateScript.STATUS_NONE,
		"Contracts (9a): contracts_enabled=false suppresses all offers")
	for i: int in range(sim_off.grid.materials.size()):
		var m: int = sim_off.grid.materials[i]
		if m != 0 and VoxelPalettes._mat_kind[m] == VoxelTypes.BrickKind.CORE:
			var slice: int = sim_off.grid.width * sim_off.grid.height
			var cz: int = i / slice
			var rem: int = i - cz * slice
			var cy: int = rem / sim_off.grid.width
			var cx: int = rem - cy * sim_off.grid.width
			sim_off.grid.damage_cell(Vector3i(cx, cy, cz), 255, true)
	sim_off.step(DT)
	_assert(sim_off.phase == VoxelTypes.GamePhase.EXPANDING,
		"Contracts (9b): contracts_enabled=false leaves stage clear & auto-advance 100% intact")

	# (10) Wave 2: thermal_shock (crew qualifies!) & called_shot (direct player hit counts; crew/collateral retires!)
	var cs_w2 := ContractStateScript.new()
	cs_w2.begin_stage_attempt(2, 4004, {
		"has_live_turret": false, "turret_fired_seen": false, "has_parry": true,
		"fire_unlocked": true, "frost_unlocked": true,
		"called_shot_target": {"active": true, "cell": Vector3i(31, 18, 45), "label": "Casting Hall Roof Lintel"},
	})
	_assert(cs_w2.accept_offer("thermal_shock"), "Contracts (10a): thermal_shock accepted")
	var ts_crew: Dictionary = cs_w2.observe_event({"type": "reaction", "reaction": "THERMAL_SHOCK", "source": "crew"})
	_assert(bool(ts_crew["completed"]) and cs_w2.status == ContractStateScript.STATUS_COMPLETED_PENDING_CLEAR,
		"Contracts (10b): thermal_shock completes on crew-triggered Thermal Shock reaction")

	cs_w2.begin_stage_attempt(2, 4005, {
		"has_live_turret": false, "turret_fired_seen": false, "has_parry": true,
		"fire_unlocked": true, "frost_unlocked": true,
		"called_shot_target": {"active": true, "cell": Vector3i(31, 18, 45), "label": "Casting Hall Roof Lintel"},
	})
	_assert(cs_w2.accept_offer("called_shot"), "Contracts (10c): called_shot accepted")
	var cs_crew_ign: Dictionary = cs_w2.observe_event({"type": "called_shot_hit", "source": "crew", "direct": true, "cell": Vector3i(31, 18, 45)})
	var cs_splash_ign: Dictionary = cs_w2.observe_event({"type": "called_shot_hit", "source": "player", "direct": false, "cell": Vector3i(31, 18, 45)})
	_assert(not bool(cs_crew_ign["changed"]) and not bool(cs_splash_ign["changed"]),
		"Contracts (10d): called_shot rejects crew hit & collateral splash hit")
	var cs_direct: Dictionary = cs_w2.observe_event({"type": "called_shot_hit", "source": "player", "direct": true, "cell": Vector3i(31, 18, 45)})
	_assert(bool(cs_direct["completed"]) and cs_w2.status == ContractStateScript.STATUS_COMPLETED_PENDING_CLEAR,
		"Contracts (10e): called_shot completes on direct player hit")

	cs_w2.begin_stage_attempt(2, 4006, {
		"has_live_turret": false, "turret_fired_seen": false, "has_parry": true,
		"fire_unlocked": false, "frost_unlocked": false,
		"called_shot_target": {"active": true, "cell": Vector3i(31, 18, 45), "label": "Casting Hall Roof Lintel"},
	})
	cs_w2.accept_offer("called_shot")
	cs_w2.on_tick_end_check_eligibility(false, false)
	_assert(cs_w2.status == ContractStateScript.STATUS_UNAVAILABLE,
		"Contracts (10f): destroying called_shot target via collateral/crew retires accepted contract cleanly")


# ==============================================================================
# ==============================================================================
# 18. High-Impact Teardown Destruction Suite (#259)
# ==============================================================================
func _test_high_impact_teardown_destruction_suite() -> void:
	# 1. Crater progression ladder: Standard (2.5) < Charged (4.0) < Perfect (5.0) < Meteor (7.0) < Cataclysm (10.0)
	var counts: Array[int] = []
	for tier: int in range(5):
		var g := VoxelGrid.new()
		StageBuilder.build_incremental_stage(0, 0, 1, g)
		var b_before: int = g.building_voxels_remaining
		var rad: float = BalanceConfigScript.get_crater_radius_for_tier(tier)
		var pwr: float = 12.0 * BalanceConfigScript.get_crater_power_mult_for_tier(tier)
		# Strike front stone wall of Stage 0 with strictly inward (-Z) ball velocity
		var target_cell := Vector3i(32, 8, 45)
		while target_cell.z < g.depth - 1 and not g.is_solid(target_cell.x, target_cell.y, target_cell.z):
			target_cell.z -= 1
		var hit_w: Vector3 = g.cell_to_world_center(target_cell)
		g.apply_ball_impact(target_cell, hit_w, 4, false, VoxelTypes.Element.NONE, tier >= 3, Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -28.0), rad, pwr, 0.0)
		var broken: int = b_before - g.building_voxels_remaining
		counts.append(broken)
	_assert(
		counts[0] >= 4
		and counts[1] > counts[0]
		and counts[2] > counts[1]
		and counts[3] > counts[2]
		and counts[4] > counts[3],
		"High-Impact Destruction: crater ladder scales monotonically (Std=%d < Chg=%d < Perf=%d < Met=%d < Cat=%d)"
		% [counts[0], counts[1], counts[2], counts[3], counts[4]]
	)

	# 2. Inward crater shift destroys more masonry than unshifted impact
	var g_in := VoxelGrid.new()
	var g_out := VoxelGrid.new()
	for gg: VoxelGrid in [g_in, g_out]:
		gg.set_plot_tier(0)
		gg.begin_bulk_edit()
		gg.fill_box(0, 0, 0, gg.width - 1, 0, gg.depth - 1, VoxelPalettes.MAT_BEDROCK)
		gg.fill_box(16, 1, 20, 48, 22, 44, VoxelPalettes.MAT_STONE_MASONRY)
		gg.end_bulk_edit()
	var face_c := Vector3i(32, 10, 44)
	var face_w: Vector3 = g_in.cell_to_world_center(face_c)
	g_in.apply_ball_impact(face_c, face_w, 2, false, VoxelTypes.Element.NONE, false, Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -26.0), 4.0, 18.0, 0.0)
	g_out.apply_ball_impact(face_c, face_w, 2, false, VoxelTypes.Element.NONE, false, Vector3.ZERO, Vector3.ZERO, 4.0, 18.0, 0.0)
	_assert(g_in.building_voxels_remaining < g_out.building_voxels_remaining,
		"High-Impact Destruction: inward penetration shift carves deeper into wall (%d vs %d left)"
		% [g_in.building_voxels_remaining, g_out.building_voxels_remaining])

	# 3. upg_crater_radius live scaling via GameSim + SweptPhysics
	var sim_cr := GameSim.new()
	sim_cr.load_incremental_stage(0, 0, 1, false)
	var b_lv0_start: int = sim_cr.grid.building_voxels_remaining
	var wall_c := Vector3i(32, 8, 45)
	while wall_c.z > 4 and not sim_cr.grid.is_solid(wall_c.x, wall_c.y, wall_c.z):
		wall_c.z -= 1
	sim_cr.grid.apply_ball_impact(wall_c, sim_cr.grid.cell_to_world_center(wall_c), 2, false, VoxelTypes.Element.NONE, false, Vector3(0, 0, 1), Vector3(0, 0, -24), BalanceConfigScript.CRATER_RADIUS_STANDARD, 10.0, 0.0)
	var d_lv0: int = b_lv0_start - sim_cr.grid.building_voxels_remaining

	sim_cr.load_incremental_stage(0, 0, 1, false)
	sim_cr.economy.scrap = 1e12
	sim_cr.try_buy_upgrade("upg_crater_radius", 5)
	var bonus_r: float = BalanceConfigScript.CRATER_RADIUS_STANDARD * (sim_cr.economy.cached_crater_mult - 1.0)
	var b_lv5_start: int = sim_cr.grid.building_voxels_remaining
	sim_cr.grid.apply_ball_impact(wall_c, sim_cr.grid.cell_to_world_center(wall_c), 2, false, VoxelTypes.Element.NONE, false, Vector3(0, 0, 1), Vector3(0, 0, -24), BalanceConfigScript.CRATER_RADIUS_STANDARD, 10.0 * sim_cr.economy.cached_crater_mult, bonus_r)
	var d_lv5: int = b_lv5_start - sim_cr.grid.building_voxels_remaining
	_assert(bonus_r > 0.5 and d_lv5 > d_lv0 * 2,
		"High-Impact Destruction: upg_crater_radius Lv5 scales crater destruction dramatically (%d -> %d voxels)" % [d_lv0, d_lv5])

	# 4. Building-only structural integrity (terrain craters keep 1.00; building craters reduce it)
	var g_int := VoxelGrid.new()
	StageBuilder.build_incremental_stage(0, 0, 1, g_int)
	_assert(is_equal_approx(g_int.get_structural_integrity(), 1.0), "Building-Only Integrity starts at 1.000")
	# Blast pure ground apron terrain well in front of the building (z=68, y=1)
	var terrain_w: Vector3 = g_int.cell_to_world_center(Vector3i(32, 1, 68))
	g_int.carve_crater(terrain_w, 3.0, 12.0, VoxelTypes.Element.NONE, 55)
	_assert(is_equal_approx(g_int.get_structural_integrity(), 1.0),
		"Building-Only Integrity ignores terrain craters (remains %.3f)" % g_int.get_structural_integrity())
	g_int.carve_crater(g_int.cell_to_world_center(wall_c), 5.0, 22.0, VoxelTypes.Element.NONE, 56)
	_assert(g_int.get_structural_integrity() < 0.999,
		"Building-Only Integrity drops cleanly on masonry damage (now %.3f)" % g_int.get_structural_integrity())

	# 5. Column-removal tower collapse brings down entire upper tower section
	var g_tow := VoxelGrid.new()
	g_tow.set_plot_tier(0)
	g_tow.begin_bulk_edit()
	g_tow.fill_box(0, 0, 0, g_tow.width - 1, 0, g_tow.depth - 1, VoxelPalettes.MAT_BEDROCK)
	g_tow.fill_box(26, 1, 30, 27, 6, 31, VoxelPalettes.MAT_TIMBER_OAK) # Left pillar
	g_tow.fill_box(36, 1, 30, 37, 6, 31, VoxelPalettes.MAT_TIMBER_OAK) # Right pillar
	g_tow.fill_box(25, 7, 28, 38, 15, 33, VoxelPalettes.MAT_BRICK_RED) # Massive 14x9x6 upper tower (756 vox)
	g_tow.end_bulk_edit()
	g_tow.carve_crater(g_tow.cell_to_world_center(Vector3i(26, 3, 30)), 3.5, 18.0, VoxelTypes.Element.NONE, 71)
	g_tow.carve_crater(g_tow.cell_to_world_center(Vector3i(36, 3, 30)), 3.5, 18.0, VoxelTypes.Element.NONE, 72)
	var col_vox: int = 0
	for cev: Dictionary in g_tow.step_structural_collapse(0.12):
		if str(cev.get("type", "")) == "collapse":
			col_vox += int(cev.get("count", 0))
	_assert(col_vox >= 500 and not g_tow.is_solid(32, 12, 30),
		"High-Impact Destruction: severing supporting pillars collapses entire upper tower (%d voxels dropped)" % col_vox)


# ==============================================================================
# 19. Milestone 4 Core: 4-Bucket Report, UpgradePreview, Records, Cinematics & Trails
# ==============================================================================
func _test_milestone4_core_analytics_preview_records_and_tiers() -> void:
	# 1. 4-Bucket Scrap Attribution & Production Report
	var econ := EconomyStateScript.new()
	econ.add_scrap(1000.0, 1.0, "manual")
	econ.add_scrap(2500.0, 1.0, "crew")
	econ.add_scrap(800.0, 1.0, "elemental")
	econ.add_contract_bonus_scrap(400.0)
	for _s: int in range(60):
		econ.tick(0.05)
	var rep: Dictionary = econ.ledger.get_production_report()
	var bd: Array = rep.get("breakdown", [])
	var seen_buckets := {}
	for item: Variant in bd:
		if item is Dictionary:
			seen_buckets[str((item as Dictionary).get("id", ""))] = float((item as Dictionary).get("rate", 0.0))
	_assert(
		float(rep.get("scrap_per_sec", 0.0)) > 0.0
		and float(rep.get("best_scrap_per_sec", 0.0)) > 0.0
		and seen_buckets.has("manual") and seen_buckets.has("crew")
		and seen_buckets.has("elemental") and seen_buckets.has("contracts"),
		"M4 Production Report: tracks live Scrap/s, peak & all 4 attribution buckets"
	)

	# 2. UpgradePreview purity (0 mutation) + BUY_MODE_NEXT_MILESTONE + Ascension ETA
	econ.scrap = 5e8
	econ.run_scrap = 5e8
	econ.lifetime_scrap = 5e8
	var scrap_snap: float = econ.scrap
	var lv_snap: int = econ.get_level("crew_pitching_cannon")
	var prev_q: Dictionary = UpgradePreviewScript.compute_upgrade_preview(econ, "crew_pitching_cannon", 10, 5000.0)
	var next_m: Dictionary = UpgradePreviewScript.compute_next_milestone_buy(econ, "crew_pitching_cannon")
	var asc_eta: Dictionary = UpgradePreviewScript.estimate_time_to_next_ascension(econ, 5000.0)
	_assert(
		is_equal_approx(econ.scrap, scrap_snap) and econ.get_level("crew_pitching_cannon") == lv_snap
		and float(prev_q.get("total_cost", 0.0)) > 0.0
		and int(next_m.get("target_level", 0)) == 10
		and bool(next_m.get("triggers_visual_tier", false))
		and int(next_m.get("new_visual_tier", 0)) == 1
		and asc_eta.has("eta_sec"),
		"M4 UpgradePreview: strictly read-only, detects Lv10 visual evolution & computes Ascension ETA"
	)

	var buy_next: Dictionary = econ.try_buy_next_milestone("crew_pitching_cannon")
	_assert(bool(buy_next.get("ok", false)) and econ.get_level("crew_pitching_cannon") == 10,
		"M4 BUY_MODE_NEXT_MILESTONE: buys Pitching Cannon cleanly to Lv10 milestone")

	# 3. 6 Visual Tier Getters
	_assert(
		econ.get_cannon_visual_tier() == 1
		and econ.get_bat_visual_tier() == 0
		and econ.get_armor_visual_tier() == 0
		and econ.get_crew_visual_tier() == 0
		and econ.get_drone_visual_tier() == 0
		and econ.get_orbital_visual_tier() == 0,
		"M4 Visual Tier Getters: Cannon Lv10 -> Tier 1, unupgraded systems -> Tier 0"
	)

	# 4. Stage Personal Records, is_farm_repeat, final_core_shatter, tier_evolved, Cosmetic Trails & Offline Breakdown
	var sim := GameSim.new()
	sim.start_new_run()
	sim.launch_serve()
	sim.economy.scrap = 1e14
	sim.economy.run_scrap = 1e14
	sim.economy.lifetime_scrap = 1e14
	var buy_ev_res: Dictionary = sim.try_buy_upgrade("crew_pitching_cannon", 10)
	var buy_step_evs: Array[Dictionary] = sim.step(DT)
	var saw_tier_ev: bool = false
	for ev: Dictionary in buy_step_evs:
		if str(ev.get("type", "")) == "tier_evolved" and str(ev.get("upgrade_id", "")) == "crew_pitching_cannon":
			saw_tier_ev = true
	_assert(bool(buy_ev_res.get("ok", false)) and saw_tier_ev,
		"M4 Tier Evolution: crossing Lv10 boundary emits tier_evolved event")

	# Clear all Stage 0 cores -> final_core_shatter, stage_new_record, neon_plasma trail unlock & stage_clear stats!
	sim.stage_elapsed_sec = 42.5
	for i: int in range(sim.grid.materials.size()):
		var m: int = sim.grid.materials[i]
		if m != 0 and VoxelPalettes._mat_kind[m] == VoxelTypes.BrickKind.CORE:
			var slice: int = sim.grid.width * sim.grid.height
			var cz: int = i / slice
			var rem: int = i - cz * slice
			var cy: int = rem / sim.grid.width
			var cx: int = rem - cy * sim.grid.width
			sim.grid.damage_cell(Vector3i(cx, cy, cz), 255, true)
	var clr_evs: Array[Dictionary] = sim.step(DT)
	var saw_final_core: bool = false
	var saw_new_rec: bool = false
	var saw_clear_summary: bool = false
	for ev: Dictionary in clr_evs:
		var et: String = str(ev.get("type", ""))
		if et == "final_core_shatter":
			saw_final_core = true
		elif et == "stage_new_record":
			saw_new_rec = true
		elif et == "stage_clear" and ev.has("clear_sec") and ev.has("voxels_destroyed"):
			saw_clear_summary = true
	_assert(
		saw_final_core and saw_new_rec and saw_clear_summary
		and sim.economy.stage_records.has("0")
		and sim.economy.is_trail_unlocked("neon_plasma")
		and sim.economy.set_cosmetic_trail("neon_plasma"),
		"M4 Stage Clear: emits final_core_shatter + stage_new_record + summary & unlocks neon_plasma trail"
	)

	# Reloading Stage 0 after clear flags is_farm_repeat = true
	sim.load_incremental_stage(0, 0, 1, false)
	_assert(sim.is_farm_repeat, "M4 Farm Repeat: replaying cleared Stage 0 sets is_farm_repeat=true")

	# Offline earnings breakdown + P0-3 Live Idle Crew Parity
	var off_bd: Dictionary = sim.build_offline_earnings_breakdown(7200.0, 3600.0, 100000.0)
	var sum_parts: float = float(off_bd.get("crew_scrap", 0.0)) + float(off_bd.get("cannon_scrap", 0.0)) + float(off_bd.get("drone_scrap", 0.0))
	_assert(absf(sum_parts - 100000.0) < 2.0 and is_equal_approx(float(off_bd.get("capped_sec", 0.0)), 3600.0),
		"M4 Offline Breakdown: splits total offline Scrap accurately across Crew/Cannons/Drones")

	# P0-4 Dead Upgrades Live Verification: upg_recycle_speed, syn_twin_cannons, syn_avalanche_bonus & Idle Crew 1Hz
	var sim_p0 := GameSim.new()
	sim_p0.start_new_run()
	sim_p0.economy.scrap = 1e14
	sim_p0.economy.run_scrap = 1e14
	sim_p0.economy.lifetime_scrap = 1e14
	sim_p0.economy.add_core_shards(100)
	sim_p0.try_buy_upgrade("crew_rookie_batter", 2)
	sim_p0.try_buy_upgrade("crew_pitching_cannon", 2)

	var rcy_d0: float = sim_p0.get_ball_recycle_delay()
	sim_p0.try_buy_upgrade("upg_recycle_speed", 3)
	var rcy_d3: float = sim_p0.get_ball_recycle_delay()
	_assert(rcy_d3 < rcy_d0 * 0.65 and sim_p0.economy.get_recycle_speed_mult() > 1.5,
		"P0-4 upg_recycle_speed measurably cuts ball recycle delay (%.3fs -> %.3fs)" % [rcy_d0, rcy_d3])

	var cad_0: float = sim_p0.workers.get_cannon_cadence(sim_p0.economy, 1.0)
	sim_p0.try_buy_upgrade("syn_twin_cannons", 2)
	var cad_2: float = sim_p0.workers.get_cannon_cadence(sim_p0.economy, 1.0)
	_assert(cad_2 < cad_0 * 0.65 and sim_p0.economy.get_twin_cannons_mult() > 1.8,
		"P0-4 syn_twin_cannons measurably accelerates Pitching Cannon cadence (%.3fs -> %.3fs)" % [cad_0, cad_2])

	var av_m0: float = sim_p0.get_collapse_scrap_mult()
	sim_p0.try_buy_upgrade("syn_avalanche_bonus", 2)
	var av_m2: float = sim_p0.get_collapse_scrap_mult()
	_assert(is_equal_approx(av_m0, 0.85) and is_equal_approx(av_m2, 3.35),
		"P0-4 syn_avalanche_bonus measurably scales collapse Scrap mult (%.2fx -> %.2fx)" % [av_m0, av_m2])

	# Verify 1Hz live idle crew Scrap ticks under "crew" matching get_idle_crew_scrap_per_sec()
	sim_p0.phase = VoxelTypes.GamePhase.SERVE
	var crew_src_before: float = float(sim_p0.economy.ledger.get_account("scrap").source_breakdown.get("crew", 0.0))
	var exp_sps: float = sim_p0.economy.get_idle_crew_scrap_per_sec(sim_p0.material_tier)
	for _t: int in range(125):
		sim_p0.step(DT)
	var crew_src_after: float = float(sim_p0.economy.ledger.get_account("scrap").source_breakdown.get("crew", 0.0))
	var off_p0: Dictionary = sim_p0.build_offline_earnings_breakdown(60.0, 60.0, exp_sps * 60.0)
	_assert(
		exp_sps > 0.0
		and (crew_src_after - crew_src_before) >= exp_sps * 0.95
		and is_equal_approx(float(off_p0.get("idle_crew_sps", -1.0)), exp_sps),
		"P0-3 Live Idle Crew & Offline Parity: 1s idle crew earned +%.1f under 'crew' (expected ~%.1f/s)"
		% [crew_src_after - crew_src_before, exp_sps]
	)


# ==============================================================================
# 20. 50-Ball Storm Peak Performance Benchmark on Tier 3 Megaplot (96x64x128)
# ==============================================================================
func _test_50_ball_storm_tier3_peak_benchmark() -> void:
	print("--- 50-Ball Storm Tier 3 Megaplot (96x64x128, 192 Chunks) Peak Benchmark ---")
	var sim := GameSim.new()
	sim.load_incremental_stage(6, 3, 2, false)
	sim.economy.scrap = 1e18
	sim.economy.run_scrap = 1e18
	sim.economy.lifetime_scrap = 1e18
	sim.economy.add_core_shards(500)
	for entry: Dictionary in EconomyCatalogScript.get_tab_entries("CREW"):
		sim.try_buy_upgrade(str(entry["id"]), 1)
	sim.try_buy_upgrade("upg_max_balls", EconomyStateScript.BUY_MODE_MAX)

	var chunk_view: Node3D = VoxelChunkViewScript.new()
	root.add_child(chunk_view)
	var t_mesh0: int = Time.get_ticks_usec()
	chunk_view.rebuild_all(sim.grid)
	var t_mesh1: int = Time.get_ticks_usec()
	var t3_mesh_ms: float = float(t_mesh1 - t_mesh0) / 1000.0
	print("[PERF] Tier 3 Megaplot 192-chunk Rust greedy rebuild (%d vis chunks): %.2f ms"
		% [chunk_view.get_visible_chunk_count(), t3_mesh_ms])
	_assert(t3_mesh_ms < 120.0 and chunk_view.get_visible_chunk_count() >= 30,
		"Perf: Tier 3 192-chunk Rust rebuild fast (%.2f ms, %d visible chunks)"
		% [t3_mesh_ms, chunk_view.get_visible_chunk_count()])

	sim.phase = VoxelTypes.GamePhase.PLAYING
	for i: int in range(50):
		var b: VoxelTypes.BallState = sim.balls[i]
		b.active = true
		b.is_split_echo = false
		b.pos = Vector3(lerpf(-16.0, 16.0, float(i) / 49.0), lerpf(3.0, 12.0, float(i % 8) / 7.0), -12.0)
		b.prev_pos = b.pos
		b.speed = 28.0
		b.vel = Vector3(sin(float(i) * 0.7) * 6.0, cos(float(i) * 0.5) * 3.0, -26.0).normalized() * 28.0
		b.return_gravity = sim.tempo.return_gravity
		b.element = (i % 4)
		b.elem_charges = 5

	var rubble: Node3D = VoxelRubbleSimScript.new()
	root.add_child(rubble)
	rubble.setup(2048)
	var spawn_c: Vector3 = sim.grid.cell_to_world_center(Vector3i(48, 14, 60))
	for _b: int in range(10):
		rubble.spawn_burst(spawn_c, Color(0.7, 0.45, 0.3), 160, 14.0, 2.5, false)

	var t_storm0: int = Time.get_ticks_usec()
	for tick: int in range(120):
		if sim.phase != VoxelTypes.GamePhase.PLAYING:
			sim.phase = VoxelTypes.GamePhase.PLAYING
		for i: int in range(50):
			if not sim.balls[i].active:
				sim.balls[i].active = true
				sim.balls[i].pos = Vector3(lerpf(-15.0, 15.0, float(i) / 49.0), 6.0, -10.0)
				sim.balls[i].prev_pos = sim.balls[i].pos
				sim.balls[i].vel = Vector3(0.0, 1.5, -26.0)
				sim.balls[i].speed = 26.0
		sim.step(DT)
		if (tick % 2) == 1:
			chunk_view.sync_dirty_chunks(sim.grid)
			rubble.step_and_upload(sim.grid, 1.0 / 60.0)
	var t_storm1: int = Time.get_ticks_usec()
	var total_storm_ms: float = float(t_storm1 - t_storm0) / 1000.0
	var avg_tick_ms: float = total_storm_ms / 120.0
	print("[PERF] 50-Ball Storm Peak (Tier 3 + 10 crew + coalesced craters + chunk remesh + %d rubble): %.3f ms/tick avg (%.2f ms for 120 ticks)"
		% [rubble.get_total_visible_count(), avg_tick_ms, total_storm_ms])
	_assert(avg_tick_ms < 8.33,
		"Perf: 50-Ball Storm Tier 3 peak stays well under 8.33 ms/tick 120Hz budget (%.3f ms/tick)" % avg_tick_ms)

	rubble.free()
	chunk_view.free()


# ==============================================================================
# 21. Wave A/B Features: F1 Away Report, F2 Procedural & Daily, F3 Replay, F4 X-Ray
# ==============================================================================
func _test_f1_f2_f3_f4_procedural_daily_replay_away_and_xray() -> void:
	print("--- F1 Away Report, F2 Procedural/Daily, F3 120Hz Replay & F4 Rust X-Ray ---")

	# F2: Same (seed, tier, biome) -> byte-identical SHA-256 hash; distinct seeds differ
	var g_a := VoxelGrid.new()
	var g_b := VoxelGrid.new()
	var g_c := VoxelGrid.new()
	var meta_a: VoxelTypes.StageMetadata = ProceduralStageBuilderScript.build_procedural_stage(g_a, 424242, 1, 2, 7, 1)
	var meta_b: VoxelTypes.StageMetadata = ProceduralStageBuilderScript.build_procedural_stage(g_b, 424242, 1, 2, 7, 1)
	var meta_c: VoxelTypes.StageMetadata = ProceduralStageBuilderScript.build_procedural_stage(g_c, 989898, 1, 2, 7, 1)
	var hash_a: String = ProceduralStageBuilderScript.compute_grid_hash(g_a)
	var hash_b: String = ProceduralStageBuilderScript.compute_grid_hash(g_b)
	var hash_c: String = ProceduralStageBuilderScript.compute_grid_hash(g_c)
	_assert(
		hash_a.length() == 64
		and hash_a == hash_b
		and hash_a != hash_c
		and meta_a.name == meta_b.name
		and g_a.remaining_destructible == g_b.remaining_destructible
		and g_a.remaining_destructible > 500
		and meta_c != null,
		"F2 Procedural: Same (seed, tier, biome) byte-identical SHA-256 (%s) & distinct seeds differ" % hash_a.substr(0, 12)
	)

	# F2: Deterministic UTC Daily seed
	var d1: Dictionary = ProceduralStageBuilderScript.compute_daily_seed_utc("2026-12-20")
	var d2: Dictionary = ProceduralStageBuilderScript.compute_daily_seed_utc("2026-12-20")
	var d3: Dictionary = ProceduralStageBuilderScript.compute_daily_seed_utc("2026-12-21")
	_assert(
		int(d1["seed"]) == int(d2["seed"])
		and int(d1["tier"]) == int(d2["tier"])
		and int(d1["biome_id"]) == int(d2["biome_id"])
		and str(d1["leaderboard_name"]) == "DAILY_2026_12_20"
		and int(d1["seed"]) != int(d3["seed"]),
		"F2 Daily UTC Seed: Deterministic per date (seed=%d, lb=%s) & changes across days" % [int(d1["seed"]), str(d1["leaderboard_name"])]
	)

	# F2: Daily Challenge isolated fixed loadout + zero career mutation on exit
	var sim_d := GameSim.new()
	sim_d.load_incremental_stage(2, 1, 2, false)
	sim_d.economy.scrap = 777777.0
	sim_d.economy.run_scrap = 555555.0
	sim_d.economy.lifetime_scrap = 999999.0
	sim_d.score = 12345
	sim_d.high_score = 54321
	var career_scrap_before: float = sim_d.economy.scrap
	var career_stage_before: int = sim_d.stage_number
	var career_tier_before: int = sim_d.plot_tier
	var career_score_before: int = sim_d.score
	var career_hi_before: int = sim_d.high_score

	var daily_snap: Dictionary = sim_d.start_daily_challenge("2026-12-20")
	var daily_active_ok: bool = sim_d.is_daily_challenge_active() and bool(daily_snap.get("active", false))
	var daily_isolated_scrap: bool = not is_equal_approx(sim_d.economy.scrap, career_scrap_before)
	# Mutate Daily economy/score heavily during run
	sim_d.economy.scrap = 123.0
	sim_d.score = 999999
	sim_d.exit_daily_challenge()
	_assert(
		daily_active_ok
		and daily_isolated_scrap
		and not sim_d.is_daily_challenge_active()
		and is_equal_approx(sim_d.economy.scrap, career_scrap_before)
		and sim_d.stage_number == career_stage_before
		and sim_d.plot_tier == career_tier_before
		and sim_d.score == career_score_before
		and sim_d.high_score == career_hi_before,
		"F2 Daily Challenge: Isolated fixed loadout & zero career mutation after exit"
	)

	# F3 Prerequisite: 120 Hz Determinism Test (record -> playback -> byte-identical grid hash, voxels, score, ball pos)
	var sim_rec := GameSim.new()
	sim_rec.load_incremental_stage(0, 0, 1, false)
	sim_rec.set_tempo_preset(VoxelTypes.TempoPreset.BALANCED)
	var init_rem_rec: int = sim_rec.grid.remaining_destructible
	var det_cores: Array[Vector3] = sim_rec.grid.get_core_world_positions()
	var det_target: Vector3 = det_cores[0] if not det_cores.is_empty() else Vector3(0.0, 4.0, -20.0)
	sim_rec.start_replay_recording()
	var total_det_ticks: int = 240
	for t: int in range(total_det_ticks):
		if t == 2:
			sim_rec.set_aim(0.0, 0.05, det_target)
			sim_rec.launch_serve()
		elif t == 20:
			sim_rec.set_move_input(Vector2(0.5, -0.2))
		elif t == 45:
			sim_rec.set_move_input(Vector2(-0.4, 0.1))
			sim_rec.request_select_element(BalanceConfigScript.ELEM_FIRE)
		elif t == 75:
			sim_rec.set_move_input(Vector2.ZERO)
			sim_rec.trigger_swing()
		elif t == 140:
			sim_rec.set_aim(-0.04, 0.06, det_target)
			sim_rec.trigger_swing()
		sim_rec.step(DT)
	sim_rec.replay.record_collapse_bookmark(90, 42, Vector3(1.0, 4.0, -18.0))
	var rec_data: Dictionary = sim_rec.stop_replay_recording()
	var hash_rec: String = ProceduralStageBuilderScript.compute_grid_hash(sim_rec.grid)
	var rem_rec: int = sim_rec.grid.remaining_destructible
	var score_rec: int = sim_rec.score
	var bpos_rec: Vector3 = sim_rec.balls[0].pos

	var sim_play := GameSim.new()
	var play_started: bool = sim_play.start_replay_playback(rec_data)
	var play_ticks: int = sim_play.replay.get_playback_total_ticks()
	for _pt: int in range(play_ticks):
		sim_play.step(DT)
	var hash_play: String = ProceduralStageBuilderScript.compute_grid_hash(sim_play.grid)
	var rem_play: int = sim_play.grid.remaining_destructible
	var score_play: int = sim_play.score
	var bpos_play: Vector3 = sim_play.balls[0].pos
	var bpos_delta: float = bpos_rec.distance_to(bpos_play)
	var best_bm: Dictionary = sim_play.replay.get_best_collapse_bookmark()
	sim_play.stop_replay_playback()
	_assert(
		play_started
		and play_ticks == total_det_ticks
		and rem_rec < init_rem_rec
		and hash_rec == hash_play
		and rem_rec == rem_play
		and score_rec == score_play
		and bpos_delta < 1e-5
		and int(best_bm.get("mass", 0)) >= 42,
		"F3 120Hz Determinism: Replay matches grid SHA-256 (%s), rem=%d/%d, score=%d, ball_delta=%.8f, best_bm=%d"
		% [hash_play.substr(0, 12), rem_play, init_rem_rec, score_play, bpos_delta, int(best_bm.get("mass", 0))]
	)

	# F1: apply_offline_progress_with_report(3600.0) clears stages while away & populates last_away_report
	var sim_away := GameSim.new()
	sim_away.load_incremental_stage(0, 0, 1, false)
	sim_away.economy.scrap = 1e12
	sim_away.economy.run_scrap = 1e12
	sim_away.economy.lifetime_scrap = 1e12
	sim_away.try_buy_upgrade("crew_rookie_batter", 15)
	sim_away.try_buy_upgrade("crew_pitching_cannon", 10)
	sim_away.try_buy_upgrade("crew_magnet_drone", 8)
	var away_rep: Dictionary = sim_away.apply_offline_progress_with_report(3600.0)
	_assert(
		int(away_rep.get("stages_cleared", 0)) > 0
		and int(away_rep.get("voxels_flattened", 0)) > 0
		and float(away_rep.get("total_scrap", 0.0)) > 0.0
		and not str(away_rep.get("summary_line", "")).is_empty()
		and int(sim_away.last_away_report.get("stages_cleared", -1)) == int(away_rep.get("stages_cleared", -2)),
		"F1 Away Report: 1h offline cleared %d stages, flattened %d voxels (%s)"
		% [int(away_rep.get("stages_cleared", 0)), int(away_rep.get("voxels_flattened", 0)), str(away_rep.get("summary_line", ""))]
	)

	# F4: VoxelKernel.compute_structural_xray() returns pillar stress & keystone hotspots without mutating grid
	var g_xr := VoxelGrid.new()
	ProceduralStageBuilderScript.build_procedural_stage(g_xr, 202612, 1, 0, 7, 1)
	var xr_hash_before: String = ProceduralStageBuilderScript.compute_grid_hash(g_xr)
	var has_kernel: bool = ClassDB.class_exists(&"VoxelKernel")
	var xr_res: Dictionary = {}
	if has_kernel:
		var vk: Variant = ClassDB.instantiate(&"VoxelKernel")
		xr_res = vk.compute_structural_xray(g_xr.materials, g_xr.flags, g_xr.width, g_xr.height, g_xr.depth, 12)
	var xr_hash_after: String = ProceduralStageBuilderScript.compute_grid_hash(g_xr)
	var p_cells: PackedInt32Array = xr_res.get("pillar_cells", PackedInt32Array())
	var p_stress: PackedFloat32Array = xr_res.get("pillar_stress", PackedFloat32Array())
	var h_cells: PackedInt32Array = xr_res.get("hotspot_cells", PackedInt32Array())
	var h_mass: PackedInt32Array = xr_res.get("hotspot_mass", PackedInt32Array())
	_assert(
		has_kernel
		and p_cells.size() > 0
		and p_cells.size() == p_stress.size()
		and h_cells.size() > 0
		and h_cells.size() <= 12
		and h_cells.size() == h_mass.size()
		and xr_hash_before == xr_hash_after,
		"F4 Rust Structural X-Ray: %d pillar cells, %d keystone hotspots, 0 grid mutation"
		% [p_cells.size(), h_cells.size()]
	)


# ==============================================================================
# 22. P1-5: Rust VoxelKernel vs GDScript Fallback Parity Suite
# ==============================================================================
func _test_p1_5_rust_vs_gdscript_parity() -> void:
	print("--- P1-5 Rust VoxelKernel vs GDScript Fallback Parity ---")
	var saved_kernel: Object = VoxelGrid._shared_kernel
	var saved_checked: bool = VoxelGrid._kernel_checked

	# Ensure Rust kernel is initialized before benchmarking parity
	var probe_grid := VoxelGrid.new()
	var rust_kernel: Object = probe_grid.get_kernel()
	_assert(rust_kernel != null, "P1-5 Parity: Native Rust VoxelKernel available for dual-path comparison")
	if rust_kernel == null:
		return

	var tempo := VoxelTypes.TempoConfig.for_preset(VoxelTypes.TempoPreset.BALANCED)
	var player_pos: Vector3 = BalanceConfigScript.PLAYER_SPAWN_POS
	var empty_gates: Array[VoxelTypes.SplitGateState] = []

	# 1) Wall bounce parity (Rust step_balls_batch vs GDScript fallback)
	var gw_r := VoxelGrid.new()
	gw_r.set_plot_tier(0)
	gw_r.clear()
	var gw_g := VoxelGrid.new()
	gw_g.set_plot_tier(0)
	gw_g.clear()

	var bw_r := VoxelTypes.BallState.new()
	bw_r.active = true
	bw_r.pos = Vector3(gw_r.court_min.x + 0.65, 4.5, -14.0)
	bw_r.prev_pos = bw_r.pos
	bw_r.speed = 24.0
	bw_r.vel = Vector3(-18.0, 1.0, -15.8).normalized() * 24.0
	bw_r.return_gravity = tempo.return_gravity

	var bw_g := VoxelTypes.BallState.new()
	bw_g.active = true
	bw_g.pos = bw_r.pos
	bw_g.prev_pos = bw_r.prev_pos
	bw_g.speed = bw_r.speed
	bw_g.vel = bw_r.vel
	bw_g.return_gravity = bw_r.return_gravity

	var wall_hits_r: int = 0
	for _t: int in range(8):
		for ev: Dictionary in SweptPhysics.step_balls([bw_r], gw_r, DT, player_pos, tempo, empty_gates):
			if str(ev.get("type", "")) == "wall_bounce":
				wall_hits_r += 1

	VoxelGrid._shared_kernel = null
	VoxelGrid._kernel_checked = true
	var wall_hits_g: int = 0
	for _t: int in range(8):
		for ev: Dictionary in SweptPhysics.step_balls([bw_g], gw_g, DT, player_pos, tempo, empty_gates):
			if str(ev.get("type", "")) == "wall_bounce":
				wall_hits_g += 1
	VoxelGrid._shared_kernel = saved_kernel if saved_kernel != null else rust_kernel
	VoxelGrid._kernel_checked = true

	var wall_pos_err: float = bw_r.pos.distance_to(bw_g.pos)
	var wall_vel_err: float = bw_r.vel.distance_to(bw_g.vel)
	_assert(
		wall_hits_r == 1
		and wall_hits_g == 1
		and bw_r.vel.x > 0.0
		and bw_g.vel.x > 0.0
		and wall_pos_err < 0.05
		and wall_vel_err < 0.10,
		"P1-5 Parity (Wall Bounce): Rust vs GDScript match (hits=%d/%d, pos_err=%.4f, vel_err=%.4f)"
		% [wall_hits_r, wall_hits_g, wall_pos_err, wall_vel_err]
	)

	# 2) Voxel wall impact, bounce & destruction parity (Rust vs GDScript fallback)
	var gv_r := VoxelGrid.new()
	gv_r.set_plot_tier(0)
	gv_r.clear()
	gv_r.fill_box(0, 0, 0, gv_r.width - 1, 0, gv_r.depth - 1, VoxelPalettes.MAT_BEDROCK)
	gv_r.fill_box(24, 1, 36, 40, 12, 38, VoxelPalettes.MAT_BRICK_RED)

	var gv_g := VoxelGrid.new()
	gv_g.set_plot_tier(0)
	gv_g.clear()
	gv_g.fill_box(0, 0, 0, gv_g.width - 1, 0, gv_g.depth - 1, VoxelPalettes.MAT_BEDROCK)
	gv_g.fill_box(24, 1, 36, 40, 12, 38, VoxelPalettes.MAT_BRICK_RED)

	var target_w: Vector3 = gv_r.cell_to_world_center(Vector3i(32, 6, 38))
	var bv_r := VoxelTypes.BallState.new()
	bv_r.active = true
	bv_r.pos = target_w + Vector3(0.0, 0.0, 2.5)
	bv_r.prev_pos = bv_r.pos
	bv_r.speed = 24.0
	bv_r.vel = Vector3(0.0, 0.0, -24.0)
	bv_r.return_gravity = tempo.return_gravity

	var bv_g := VoxelTypes.BallState.new()
	bv_g.active = true
	bv_g.pos = bv_r.pos
	bv_g.prev_pos = bv_r.prev_pos
	bv_g.speed = bv_r.speed
	bv_g.vel = bv_r.vel
	bv_g.return_gravity = bv_r.return_gravity

	var vox_breaks_r: int = 0
	var vox_cell_r := Vector3i(-1, -1, -1)
	for _t: int in range(24):
		for ev: Dictionary in SweptPhysics.step_balls([bv_r], gv_r, DT, player_pos, tempo, empty_gates):
			if str(ev.get("type", "")) == "brick_break":
				vox_breaks_r += 1
				if vox_cell_r.x < 0:
					vox_cell_r = ev.get("cell", Vector3i(-1, -1, -1))

	VoxelGrid._shared_kernel = null
	VoxelGrid._kernel_checked = true
	var vox_breaks_g: int = 0
	var vox_cell_g := Vector3i(-1, -1, -1)
	for _t: int in range(24):
		for ev: Dictionary in SweptPhysics.step_balls([bv_g], gv_g, DT, player_pos, tempo, empty_gates):
			if str(ev.get("type", "")) == "brick_break":
				vox_breaks_g += 1
				if vox_cell_g.x < 0:
					vox_cell_g = ev.get("cell", Vector3i(-1, -1, -1))
	VoxelGrid._shared_kernel = saved_kernel if saved_kernel != null else rust_kernel
	VoxelGrid._kernel_checked = true

	var vox_pos_err: float = bv_r.pos.distance_to(bv_g.pos)
	var vox_rem_diff: int = absi(gv_r.remaining_destructible - gv_g.remaining_destructible)
	_assert(
		vox_breaks_r >= 1
		and vox_breaks_g >= 1
		and vox_cell_r == vox_cell_g
		and bv_r.vel.z > 0.0
		and bv_g.vel.z > 0.0
		and vox_pos_err < 0.25
		and vox_rem_diff <= 2,
		"P1-5 Parity (Voxel Hit & Bounce): Rust vs GDScript hit cell=%s/%s, rem=%d/%d, pos_err=%.4f"
		% [str(vox_cell_r), str(vox_cell_g), gv_r.remaining_destructible, gv_g.remaining_destructible, vox_pos_err]
	)

	# 3) Crater carving parity (Rust VoxelKernel.carve_crater vs GDScript _carve_crater_gdscript)
	var gc_r := VoxelGrid.new()
	gc_r.set_plot_tier(0)
	gc_r.clear()
	gc_r.fill_box(0, 0, 0, gc_r.width - 1, 0, gc_r.depth - 1, VoxelPalettes.MAT_BEDROCK)
	gc_r.fill_box(22, 1, 30, 42, 14, 46, VoxelPalettes.MAT_TIMBER_OAK)
	gc_r.fill_box(26, 4, 34, 38, 10, 42, VoxelPalettes.MAT_STONE_MASONRY)

	var gc_g := VoxelGrid.new()
	gc_g.set_plot_tier(0)
	gc_g.clear()
	gc_g.fill_box(0, 0, 0, gc_g.width - 1, 0, gc_g.depth - 1, VoxelPalettes.MAT_BEDROCK)
	gc_g.fill_box(22, 1, 30, 42, 14, 46, VoxelPalettes.MAT_TIMBER_OAK)
	gc_g.fill_box(26, 4, 34, 38, 10, 42, VoxelPalettes.MAT_STONE_MASONRY)

	var crater_w: Vector3 = gc_r.cell_to_world_center(Vector3i(32, 7, 38))
	var cres_r: Dictionary = gc_r.carve_crater(crater_w, 4.0, 26.0, VoxelTypes.Element.FIRE, 4242)

	VoxelGrid._shared_kernel = null
	VoxelGrid._kernel_checked = true
	var cres_g: Dictionary = gc_g.carve_crater(crater_w, 4.0, 26.0, VoxelTypes.Element.FIRE, 4242)
	VoxelGrid._shared_kernel = saved_kernel if saved_kernel != null else rust_kernel
	VoxelGrid._kernel_checked = saved_checked if saved_kernel != null else true

	var d_r: int = int(cres_r.get("destroyed_count", 0))
	var d_g: int = int(cres_g.get("destroyed_count", 0))
	var s_r: int = int(cres_r.get("soot_count", 0))
	var s_g: int = int(cres_g.get("soot_count", 0))
	var diff_pct: float = float(absi(d_r - d_g)) / float(maxi(1, maxi(d_r, d_g)))
	_assert(
		d_r > 50
		and d_g > 50
		and diff_pct <= 0.15
		and not gc_r.is_solid(32, 7, 38)
		and not gc_g.is_solid(32, 7, 38)
		and s_r > 0
		and s_g > 0
		and gc_r.get_mat(32, 0, 38) == VoxelPalettes.MAT_BEDROCK
		and gc_g.get_mat(32, 0, 38) == VoxelPalettes.MAT_BEDROCK,
		"P1-5 Parity (Crater Carve): Rust destroyed=%d (soot=%d) vs GDScript destroyed=%d (soot=%d), delta=%.2f%%"
		% [d_r, s_r, d_g, s_g, diff_pct * 100.0]
	)


# ==============================================================================
# 23. Milestone 5: Projectile Evolution Trees (18 Nodes, 5 Trees, Signature Impacts)
# ==============================================================================
func _test_milestone5_projectile_evolution_trees() -> void:
	print("--- Milestone 5: Projectile Evolution Trees ---")

	# 1) 21-node JSON schema load & 6 element trees (Std, Fire, Frost, Volt, Poison, Void)
	var all_nodes: Array[Dictionary] = ProjectileEvolutionScript.get_all_nodes()
	var n_std: int = ProjectileEvolutionScript.get_tree_nodes(0).size()
	var n_fire: int = ProjectileEvolutionScript.get_tree_nodes(1).size()
	var n_frost: int = ProjectileEvolutionScript.get_tree_nodes(2).size()
	var n_volt: int = ProjectileEvolutionScript.get_tree_nodes(3).size()
	var n_poison: int = ProjectileEvolutionScript.get_tree_nodes(4).size()
	var n_void: int = ProjectileEvolutionScript.get_tree_nodes(5).size()
	_assert(
		all_nodes.size() == 21
		and n_std == 3 and n_fire == 6 and n_frost == 3 and n_volt == 3 and n_poison == 3 and n_void == 3
		and ProjectileEvolutionScript.is_valid_id("fire_supernova")
		and ProjectileEvolutionScript.is_valid_id("std_planet_crusher")
		and ProjectileEvolutionScript.is_valid_id("void_devourer")
		and not ProjectileEvolutionScript.is_valid_id("nonexistent_evo"),
		"M5+M12 Evolution JSON: Loaded all 21 nodes across 6 trees (Std=%d Fire=%d Frost=%d Volt=%d Poison=%d Void=%d)"
		% [n_std, n_fire, n_frost, n_volt, n_poison, n_void]
	)

	# 2) Fire dual-branch prereq gating, atomic unlock, auto-equip without downgrade & switching
	var sim := GameSim.new()
	sim.load_incremental_stage(0, 0, 1, false)
	sim.economy.scrap = 1e12
	sim.economy.run_scrap = 1e12
	sim.economy.lifetime_scrap = 1e12
	sim.economy.add_core_shards(500)
	sim.economy.record_stage_clear(2, 0)
	sim.economy.ledger.grant_raw("essence", 1e6, "test")

	var blocked_t2: bool = not sim.economy.can_unlock_evolution("fire_wildfire") and not sim.try_unlock_evolution("fire_wildfire")
	var blocked_b2: bool = not sim.economy.can_unlock_evolution("fire_cluster_bomb")
	var u_a1: bool = sim.try_unlock_evolution("fire_napalm")
	var u_a2: bool = sim.try_unlock_evolution("fire_wildfire")
	var u_a3: bool = sim.try_unlock_evolution("fire_solar_inferno")
	var active_after_a3: String = sim.economy.get_active_evolution_id(1)
	# Unlocking lower-tier Branch B T1 must NOT downgrade already-equipped Branch A T3
	var u_b1: bool = sim.try_unlock_evolution("fire_explosive")
	var kept_a3: bool = (sim.economy.get_active_evolution_id(1) == "fire_solar_inferno")
	var u_b2: bool = sim.try_unlock_evolution("fire_cluster_bomb")
	var u_b3: bool = sim.try_unlock_evolution("fire_supernova")
	var switched_a: bool = sim.select_evolution("fire_solar_inferno") and sim.economy.get_active_evolution_id(1) == "fire_solar_inferno"
	var switched_b: bool = sim.select_evolution("fire_supernova") and sim.economy.get_active_evolution_id(1) == "fire_supernova"
	var saw_unlock_ev: bool = false
	for ev: Dictionary in sim.step(DT):
		if str(ev.get("type", "")) == "evolution_unlocked":
			saw_unlock_ev = true
	_assert(
		blocked_t2 and blocked_b2
		and u_a1 and u_a2 and u_a3 and active_after_a3 == "fire_solar_inferno"
		and u_b1 and kept_a3 and u_b2 and u_b3
		and switched_a and switched_b and saw_unlock_ev,
		"M5 Dual-Branch Fire: Prereq gating, non-downgrading auto-equip, A<->B switching & evolution_unlocked event"
	)

	# 3) Serve stamping & signature impact helpers across all 5 trees
	var baseline_vox: int = _run_m5_impact_probe(0, "")
	var planet_res: Dictionary = _run_m5_impact_probe_detail(0, "std_planet_crusher", ["std_steel_ball", "std_wrecking_ball", "std_planet_crusher"])
	var cluster_res: Dictionary = _run_m5_impact_probe_detail(1, "fire_cluster_bomb", ["fire_explosive", "fire_cluster_bomb"])
	var supernova_res: Dictionary = _run_m5_impact_probe_detail(1, "fire_supernova", ["fire_explosive", "fire_cluster_bomb", "fire_supernova"])
	var abszero_res: Dictionary = _run_m5_impact_probe_detail(2, "frost_absolute_zero", ["frost_icicle", "frost_glacial_spear", "frost_absolute_zero"])
	var thunder_res: Dictionary = _run_m5_impact_probe_detail(3, "volt_thunder_god", ["volt_chain", "volt_tesla_storm", "volt_thunder_god"])
	var bio_res: Dictionary = _run_m5_impact_probe_detail(4, "poison_biohazard", ["poison_corrosive_acid", "poison_plague", "poison_biohazard"])

	_assert(
		int(planet_res["broken"]) > baseline_vox * 2
		and bool(planet_res["saw_evo_event"])
		and str(planet_res["stamped_id"]) == "std_planet_crusher",
		"M5 Standard Planet Crusher: Serve-stamped & carves massively deeper (%d vs base %d vox) + emits evolution_impact"
		% [int(planet_res["broken"]), baseline_vox]
	)
	_assert(
		int(cluster_res["broken"]) > baseline_vox
		and int(supernova_res["broken"]) > int(cluster_res["broken"])
		and bool(cluster_res["saw_evo_event"])
		and bool(supernova_res["saw_evo_event"]),
		"M5 Fire B Cluster Bomb (%d vox) & Supernova (%d vox): Radial sub-craters & evolution_impact verified"
		% [int(cluster_res["broken"]), int(supernova_res["broken"])]
	)
	_assert(
		int(abszero_res["broken"]) > baseline_vox
		and bool(abszero_res["saw_evo_event"])
		and int(thunder_res["broken"]) > baseline_vox
		and bool(thunder_res["saw_evo_event"])
		and int(bio_res["broken"]) > baseline_vox
		and bool(bio_res["saw_evo_event"]),
		"M5 Frost Absolute Zero (%d), Lightning Thunder God (%d) & Poison Biohazard (%d): Signature impacts & events verified"
		% [int(abszero_res["broken"]), int(thunder_res["broken"]), int(bio_res["broken"])]
	)


func _run_m5_impact_probe(elem_id: int, evo_id: String) -> int:
	var res: Dictionary = _run_m5_impact_probe_detail(elem_id, evo_id, [])
	return int(res.get("broken", 0))


func _run_m5_impact_probe_detail(elem_id: int, evo_id: String, unlock_chain: Array[String]) -> Dictionary:
	var sim := GameSim.new()
	sim.load_incremental_stage(0, 0, 1, false)
	sim.economy.scrap = 1e14
	sim.economy.run_scrap = 1e14
	sim.economy.lifetime_scrap = 1e14
	sim.economy.add_core_shards(1000)
	sim.economy.record_stage_clear(2, 0)
	sim.economy.ledger.grant_raw("essence", 1e7, "test")
	if elem_id == BalanceConfigScript.ELEM_POISON:
		sim.try_buy_upgrade("elem_poison_unlock", 1)
	for uid: String in unlock_chain:
		sim.try_unlock_evolution(uid)
	if not evo_id.is_empty():
		sim.select_evolution(evo_id)
	if elem_id > 0:
		sim.request_select_element(elem_id)

	sim.grid.clear()
	sim.grid.fill_box(0, 0, 0, sim.grid.width - 1, 0, sim.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim.grid.fill_box(18, 1, 24, 46, 18, 42, VoxelPalettes.MAT_BRICK_RED)
	sim.grid.set_voxel(4, 1, 10, VoxelPalettes.MAT_CORE_MAGENTA)
	if elem_id == VoxelTypes.Element.FROST:
		for z: int in range(34, 43):
			for y: int in range(4, 12):
				for x: int in range(28, 37):
					sim.grid.set_elem_status(x, y, z, VoxelTypes.ElemStatus.FROZEN, 6.0)

	var before_rem: int = sim.grid.remaining_destructible
	var target_w: Vector3 = sim.grid.cell_to_world_center(Vector3i(32, 8, 42))
	sim.set_aim(0.0, 0.0, target_w)
	sim.launch_serve()
	var stamped: String = sim.balls[0].evolution_id
	# Place ball cleanly in front of the target wall heading straight in
	var b: VoxelTypes.BallState = sim.balls[0]
	b.active = true
	b.element = elem_id
	b.elem_charges = 5 if elem_id > 0 else 0
	b.evolution_id = evo_id
	b.pos = target_w + Vector3(0.0, 0.0, 2.2)
	b.prev_pos = b.pos
	b.speed = 26.0
	b.vel = Vector3(0.0, 0.0, -26.0)

	var saw_evo_ev: bool = false
	for _t: int in range(30):
		for ev: Dictionary in sim.step(DT):
			if str(ev.get("type", "")) == "evolution_impact" and str(ev.get("evo_id", "")) == evo_id:
				saw_evo_ev = true
	var broken: int = maxi(0, before_rem - sim.grid.remaining_destructible)
	return {
		"broken": broken,
		"saw_evo_event": saw_evo_ev,
		"stamped_id": stamped,
	}


# ==============================================================================
# 24. Milestone 6: Boss Megastructures (5 Bosses) & 8 Dynamic Stage Modifiers
# ==============================================================================
func _test_milestone6_boss_megastructures_and_modifiers() -> void:
	print("--- Milestone 6: Boss Megastructures & 8 Dynamic Stage Modifiers ---")

	# 1) All 5 Boss Megastructures cadence, cycling, build & tracked structural components
	var expected_bosses: Array[String] = [
		"iron_cathedral",
		"walking_foundry",
		"frozen_leviathan",
		"clockwork_colossus",
		"worldbreaker",
	]
	var cadence_ok: bool = (
		not BossStageBuilderScript.is_boss_stage(0)
		and not BossStageBuilderScript.is_boss_stage(8)
		and BossStageBuilderScript.is_boss_stage(9)
		and BossStageBuilderScript.is_boss_stage(49)
		and BossStageBuilderScript.get_boss_id_for_stage(59) == "iron_cathedral"
	)
	var all_built_ok: bool = true
	var g_boss := VoxelGrid.new()
	for bi: int in range(expected_bosses.size()):
		var bid: String = expected_bosses[bi]
		var s_idx: int = 9 + bi * 10
		if BossStageBuilderScript.get_boss_id_for_stage(s_idx) != bid:
			all_built_ok = false
		var bdata: Dictionary = BossStageBuilderScript.build_boss_stage(g_boss, bid, 1, s_idx, 1)
		var comps: Array = bdata.get("components", [])
		if str(bdata.get("boss_id", "")) != bid or comps.size() != 4 or g_boss.remaining_cores < 10:
			all_built_ok = false
		for c: Variant in comps:
			if not (c is Dictionary) or int((c as Dictionary).get("initial_voxels", 0)) < 20:
				all_built_ok = false
	_assert(
		cadence_ok and all_built_ok,
		"M6 Boss Builders: All 5 Megastructures build cleanly with 4 tracked components & >=10 cores each"
	)

	# 2) Iron Cathedral: Boss intro + live component break detection
	var sim_b := GameSim.new()
	sim_b.load_incremental_stage(9, 1, 1, false)
	var snap_cat: Dictionary = sim_b.get_boss_snapshot()
	var saw_intro: bool = false
	for ev: Dictionary in sim_b.step(DT):
		if str(ev.get("type", "")) == "boss_intro":
			saw_intro = true
	sim_b.launch_serve()
	var comp0: Dictionary = sim_b.boss._components[0] if not sim_b.boss._components.is_empty() else {}
	var bmin: Vector3i = comp0.get("bounds_min", Vector3i.ZERO)
	var bmax: Vector3i = comp0.get("bounds_max", Vector3i.ZERO)
	for cz: int in range(bmin.z, bmax.z + 1):
		for cy: int in range(bmin.y, bmax.y + 1):
			for cx: int in range(bmin.x, bmax.x + 1):
				if sim_b.grid.in_bounds(cx, cy, cz) and sim_b.grid.is_solid(cx, cy, cz):
					var m_c: int = sim_b.grid.get_mat(cx, cy, cz)
					if m_c != VoxelPalettes.MAT_BEDROCK and VoxelPalettes._mat_kind[m_c] != VoxelTypes.BrickKind.CORE:
						sim_b.grid.damage_cell(Vector3i(cx, cy, cz), 255, true)
	var saw_comp_break: bool = false
	for _t: int in range(25):
		for ev: Dictionary in sim_b.step(DT):
			if str(ev.get("type", "")) == "boss_component_broken":
				saw_comp_break = true
	var snap_cat_after: Dictionary = sim_b.get_boss_snapshot()
	_assert(
		bool(snap_cat.get("active", false))
		and str(snap_cat.get("boss_id", "")) == "iron_cathedral"
		and saw_intro
		and saw_comp_break
		and int(snap_cat_after.get("components_intact", 4)) <= 3,
		"M6 BossController (Iron Cathedral): boss_intro & component break detected (%d/4 intact)"
		% int(snap_cat_after.get("components_intact", 4))
	)

	# 3) Clockwork Colossus: Timed weak-point exposure window & damage multiplier scaling
	var sim_clk := GameSim.new()
	sim_clk.load_incremental_stage(39, 1, 1, false)
	sim_clk.launch_serve()
	var wp_init_open: bool = bool(sim_clk.get_boss_snapshot().get("weak_point_open", true))
	var dmg_closed: float = sim_clk.boss.get_damage_mult_for_hit(Vector3(0.0, 6.0, -18.0))
	var saw_wp_ev: bool = false
	for _t: int in range(780): # 6.5s > 6.0s CLOCKWORK_SHIELDED_SEC
		sim_clk.phase = VoxelTypes.GamePhase.PLAYING
		for ev: Dictionary in sim_clk.step(DT):
			if str(ev.get("type", "")) == "boss_weak_point_changed":
				saw_wp_ev = true
		if bool(sim_clk.get_boss_snapshot().get("weak_point_open", false)):
			break
	var wp_after_open: bool = bool(sim_clk.get_boss_snapshot().get("weak_point_open", false))
	var dmg_open: float = sim_clk.boss.get_damage_mult_for_hit(Vector3(0.0, 6.0, -18.0))
	_assert(
		not wp_init_open and wp_after_open and saw_wp_ev and dmg_open > dmg_closed,
		"M6 BossController (Clockwork Colossus): Weak-point window opens on schedule (dmg %.2fx -> %.2fx)"
		% [dmg_closed, dmg_open]
	)

	# 4) Worldbreaker: 3-Phase shifts, defeat event, permanent unlock bonus & Ascension persistence
	var sim_wb := GameSim.new()
	sim_wb.load_incremental_stage(49, 1, 1, false)
	sim_wb.launch_serve()
	var wb_max_p: int = int(sim_wb.get_boss_snapshot().get("max_phases", 1))
	# Break 2 of Worldbreaker's 4 tracked turret pods -> drives intact_comps <= 2 -> Phase 2 shift cleanly
	var slice_wb: int = sim_wb.grid.width * sim_wb.grid.height
	for ci: int in range(mini(2, sim_wb.boss._components.size())):
		var wc: Dictionary = sim_wb.boss._components[ci]
		var wmin: Vector3i = wc.get("bounds_min", Vector3i.ZERO)
		var wmax: Vector3i = wc.get("bounds_max", Vector3i.ZERO)
		for cz: int in range(wmin.z, wmax.z + 1):
			for cy: int in range(wmin.y, wmax.y + 1):
				for cx: int in range(wmin.x, wmax.x + 1):
					if sim_wb.grid.in_bounds(cx, cy, cz) and sim_wb.grid.is_solid(cx, cy, cz):
						var mw: int = sim_wb.grid.get_mat(cx, cy, cz)
						if mw != VoxelPalettes.MAT_BEDROCK and VoxelPalettes._mat_kind[mw] != VoxelTypes.BrickKind.CORE:
							sim_wb.grid.damage_cell(Vector3i(cx, cy, cz), 255, true)
	var saw_phase_shift: bool = false
	for _t: int in range(30):
		sim_wb.phase = VoxelTypes.GamePhase.PLAYING
		for ev: Dictionary in sim_wb.step(DT):
			if str(ev.get("type", "")) == "boss_phase_shift":
				saw_phase_shift = true
	var wb_phase_now: int = int(sim_wb.get_boss_snapshot().get("phase", 1))
	# Break remaining cores to defeat Worldbreaker
	for i: int in range(sim_wb.grid.materials.size()):
		var m: int = sim_wb.grid.materials[i]
		if m != 0 and VoxelPalettes._mat_kind[m] == VoxelTypes.BrickKind.CORE:
			var cz: int = i / slice_wb
			var rem_i: int = i - cz * slice_wb
			var cy: int = rem_i / sim_wb.grid.width
			var cx: int = rem_i - cy * sim_wb.grid.width
			sim_wb.grid.damage_cell(Vector3i(cx, cy, cz), 255, true)
	var saw_boss_defeat: bool = false
	for _t: int in range(5):
		for ev: Dictionary in sim_wb.step(DT):
			if str(ev.get("type", "")) == "boss_defeated" and str(ev.get("boss_id", "")) == "worldbreaker":
				saw_boss_defeat = true
	var wb_defeated: bool = sim_wb.economy.is_boss_defeated("worldbreaker")
	var wb_bonuses: Dictionary = sim_wb.economy.get_boss_unlock_bonuses()
	sim_wb.economy.run_scrap = 5e8
	sim_wb.economy.lifetime_scrap = 5e8
	sim_wb.economy.perform_ascension()
	var survives_asc: bool = sim_wb.economy.is_boss_defeated("worldbreaker")
	_assert(
		wb_max_p == 3
		and saw_phase_shift
		and wb_phase_now >= 2
		and saw_boss_defeat
		and wb_defeated
		and float(wb_bonuses.get("all_scrap_mult", 1.0)) > 1.20
		and survives_asc,
		"M6 BossController (Worldbreaker): 3-phase shift (P%d), boss_defeated, +25%% All-Scrap unlock & Ascension persistence"
		% wb_phase_now
	)

	# 5) All 8 StageModifiers: deterministic selection, tutorial suppression, grid mutations & live sim behavior
	var mod_ids: Array[String] = StageModifiersScript.get_all_ids()
	var tut_empty: bool = StageModifiersScript.pick_for_stage(0, 1001).is_empty() and StageModifiersScript.pick_for_stage(1, 2002).is_empty()
	var pick_a: String = StageModifiersScript.pick_for_stage(5, 77777)
	var pick_b: String = StageModifiersScript.pick_for_stage(5, 77777)

	var g_gold := VoxelGrid.new()
	StageBuilder.build_incremental_stage(2, 0, 1, g_gold)
	var gold_res: Dictionary = StageModifiersScript.apply_to_grid(g_gold, "gold_rush", 101)
	var g_glass := VoxelGrid.new()
	StageBuilder.build_incremental_stage(2, 0, 1, g_glass)
	var glass_res: Dictionary = StageModifiersScript.apply_to_grid(g_glass, "glass_cannon", 101)
	var g_reinf := VoxelGrid.new()
	StageBuilder.build_incremental_stage(2, 0, 1, g_reinf)
	var reinf_res: Dictionary = StageModifiersScript.apply_to_grid(g_reinf, "reinforced", 101)
	var g_vol := VoxelGrid.new()
	StageBuilder.build_incremental_stage(2, 0, 1, g_vol)
	var vol_res: Dictionary = StageModifiersScript.apply_to_grid(g_vol, "volatile", 101)
	_assert(
		mod_ids.size() == 8
		and tut_empty
		and not pick_a.is_empty()
		and pick_a == pick_b
		and int(gold_res.get("modified_cells", 0)) > 0
		and int(glass_res.get("modified_cells", 0)) > 0
		and int(reinf_res.get("modified_cells", 0)) > 0
		and int(vol_res.get("modified_cells", 0)) > 0,
		"M6 StageModifiers: All 8 registered, deterministic pick (%s), tutorial empty & grid mutations applied" % pick_a
	)

	# Live GameSim modifier mechanics: earthquake tremor, gravity_flux, ball_frenzy, overcharged
	var sim_m := GameSim.new()
	sim_m.load_incremental_stage(2, 0, 1, false)
	sim_m.active_modifier_id = "gravity_flux"
	var grav_m: float = sim_m.get_active_modifier_gravity_mult()
	sim_m.active_modifier_id = "overcharged"
	var ov_turret: float = sim_m.get_active_modifier_turret_rate_mult()
	var ov_scrap: float = sim_m.get_active_modifier_scrap_mult()
	sim_m.active_modifier_id = "ball_frenzy"
	var bf_bonus: int = sim_m.get_active_modifier_bonus_balls()
	sim_m.launch_serve()
	var bf_active_balls: int = sim_m.active_ball_count
	sim_m.active_modifier_id = "earthquake"
	sim_m._earthquake_timer = 8.95
	var saw_eq: bool = false
	for _t: int in range(20):
		sim_m.phase = VoxelTypes.GamePhase.PLAYING
		for ev: Dictionary in sim_m.step(DT):
			if str(ev.get("type", "")) == "earthquake_tremor":
				saw_eq = true
	_assert(
		grav_m < 0.70
		and ov_turret > 1.50
		and ov_scrap > 1.30
		and bf_bonus == 2
		and bf_active_balls >= 2
		and saw_eq,
		"M6 Live Modifiers: gravity_flux=%.2f, overcharged(turret=%.2fx, scrap=%.2fx), ball_frenzy(+%d -> %d balls), earthquake_tremor=%s"
		% [grav_m, ov_turret, ov_scrap, bf_bonus, bf_active_balls, str(saw_eq)]
	)


# ==============================================================================
# 25. Milestone 7: 3-Branch Prestige Skill Tree & Programmable Auto-Foreman
# ==============================================================================
func _test_milestone7_prestige_tree_and_auto_foreman() -> void:
	print("--- Milestone 7: 3-Branch Prestige Skill Tree & Programmable Foreman ---")

	# 1) 12 Prestige Tree nodes across 3 branches
	var all_pt: Array[Dictionary] = PrestigeTreeScript.get_all_nodes()
	var n_demo: int = PrestigeTreeScript.get_branch_nodes("demolition").size()
	var n_auto: int = PrestigeTreeScript.get_branch_nodes("automation").size()
	var n_elem: int = PrestigeTreeScript.get_branch_nodes("elemental").size()
	_assert(
		all_pt.size() == 12
		and n_demo == 4 and n_auto == 4 and n_elem == 4
		and PrestigeTreeScript.is_valid_id("pt_demo_crit")
		and PrestigeTreeScript.is_valid_id("pt_auto_foreman")
		and PrestigeTreeScript.is_valid_id("pt_elem_infusion")
		and not PrestigeTreeScript.is_valid_id("pt_invalid"),
		"M7 PrestigeTree JSON: Loaded all 12 nodes across 3 branches (Demo=%d Auto=%d Elem=%d)" % [n_demo, n_auto, n_elem]
	)

	# 2) Prereq gating, Permit spend, Evolution discount & 100% Free Respec refund
	var sim := GameSim.new()
	sim.load_incremental_stage(0, 0, 1, false)
	sim.economy.demolition_permits = 200
	sim.economy.total_permits_earned = 200
	var start_permits: int = sim.economy.demolition_permits
	var start_earned: int = sim.economy.total_permits_earned

	var blocked_child: bool = not sim.economy.can_buy_prestige_node("pt_demo_collapse") and not sim.try_buy_prestige_node("pt_demo_collapse")
	var bought_chain: bool = (
		sim.try_buy_prestige_node("pt_demo_craters")
		and sim.try_buy_prestige_node("pt_demo_collapse")
		and sim.try_buy_prestige_node("pt_demo_armor")
		and sim.try_buy_prestige_node("pt_demo_crit")
		and sim.try_buy_prestige_node("pt_elem_charges")
		and sim.try_buy_prestige_node("pt_elem_compound")
		and sim.try_buy_prestige_node("pt_elem_evo_disc")
		and sim.try_buy_prestige_node("pt_elem_infusion")
	)
	var spent_permits: int = start_permits - sim.economy.demolition_permits
	var bonuses: Dictionary = sim.economy.get_prestige_bonuses()
	var refunded: int = sim.respec_prestige_tree()
	_assert(
		blocked_child
		and bought_chain
		and spent_permits > 0
		and float(bonuses.get("armor_dmg_mult", 1.0)) > 1.15
		and float(bonuses.get("crit_chance", 0.0)) >= 0.10
		and float(bonuses.get("evo_cost_mult", 1.0)) <= 0.91
		and refunded == spent_permits
		and sim.economy.demolition_permits == start_permits
		and sim.economy.total_permits_earned == start_earned
		and sim.economy.get_prestige_rank("pt_demo_crit") == 0,
		"M7 PrestigeTree Spend & Free Respec: Prereq gated, spent %d -> refunded %d (100%% exact, earned unchanged)" % [spent_permits, refunded]
	)

	# 3) AutoForeman: reserve %, priority, auto-refinery, live worker sync & strict Daily isolation
	var sim_f := GameSim.new()
	sim_f.load_incremental_stage(0, 0, 1, false)
	sim_f.economy.demolition_permits = 200
	sim_f.economy.total_permits_earned = 200
	sim_f.try_buy_prestige_node("pt_auto_foreman")
	sim_f.try_buy_prestige_node("pt_auto_targeting")
	sim_f.try_buy_prestige_node("pt_auto_offline")
	sim_f.try_buy_prestige_node("pt_auto_refinery")
	sim_f.economy.scrap = 1e9
	sim_f.economy.run_scrap = 1e9
	sim_f.economy.lifetime_scrap = 1e9
	sim_f.economy.record_stage_clear(2, 0)
	sim_f.economy.add_core_shards(100)
	sim_f.set_foreman_config({
		"enabled": true,
		"priority": "crew",
		"min_reserve_pct": 0.20,
		"buy_milestones_only": false,
		"preferred_crew": "batters",
		"auto_stage_advance": true,
		"auto_refinery_enabled": true,
		"refinery_scrap_threshold": 100000.0,
	})
	var crew_before: int = sim_f.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER)
	var saw_auto_buy: bool = false
	var saw_auto_ref: bool = false
	for _t: int in range(620): # 5.16s -> 5 AutoForeman 1Hz ticks (clears cheap starters + hires batters)
		for ev: Dictionary in sim_f.step(DT):
			var et: String = str(ev.get("type", ""))
			if et == "foreman_auto_buy":
				saw_auto_buy = true
			elif et == "foreman_auto_refine":
				saw_auto_ref = true
	var crew_after: int = sim_f.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER)
	var workers_synced: bool = sim_f.workers.crew.size() > 0

	# Reserve % guard: with 80% reserve & scrap=100, a cost > 20 must NOT be purchased
	var sim_res := GameSim.new()
	sim_res.load_incremental_stage(0, 0, 1, false)
	sim_res.economy.demolition_permits = 10
	sim_res.try_buy_prestige_node("pt_auto_foreman")
	sim_res.economy.scrap = 30.0
	sim_res.economy.run_scrap = 30.0
	sim_res.set_foreman_config({"enabled": true, "priority": "crew", "min_reserve_pct": 0.80})
	var res_buys: int = 0
	for _t: int in range(135):
		for ev: Dictionary in sim_res.step(DT):
			if str(ev.get("type", "")) == "foreman_auto_buy":
				res_buys += 1

	# Strict Daily isolation: AutoForeman must NOT fire during Daily Challenge, and restores config on exit
	sim_f.start_daily_challenge("2026-12-20")
	sim_f.economy.scrap = 1e9
	var daily_buys: int = 0
	for _t: int in range(135):
		for ev: Dictionary in sim_f.step(DT):
			if str(ev.get("type", "")) == "foreman_auto_buy" or str(ev.get("type", "")) == "foreman_auto_refine":
				daily_buys += 1
	sim_f.exit_daily_challenge()
	var cfg_restored: bool = bool(sim_f.get_foreman_config().get("enabled", false)) and str(sim_f.get_foreman_config().get("preferred_crew", "")) == "batters"
	_assert(
		saw_auto_buy and saw_auto_ref and crew_after > crew_before and workers_synced
		and res_buys == 0 and daily_buys == 0 and cfg_restored,
		"M7 AutoForeman: 1Hz buy (%d->%d batters) & auto-refine, worker sync, 80%% reserve guard & 0 Daily leakage" % [crew_before, crew_after]
	)

	# 4) Live Combat Prestige Bonuses: pt_elem_infusion starting charge, pt_demo_armor pen & pt_demo_crit 2.5x
	var sim_c := GameSim.new()
	sim_c.economy.demolition_permits = 300
	sim_c.economy.total_permits_earned = 300
	for _r: int in range(5):
		sim_c.try_buy_prestige_node("pt_demo_craters")
	for _r: int in range(5):
		sim_c.try_buy_prestige_node("pt_demo_collapse")
	for _r: int in range(5):
		sim_c.try_buy_prestige_node("pt_demo_armor")
	for _r: int in range(3):
		sim_c.try_buy_prestige_node("pt_demo_crit")
	sim_c.try_buy_prestige_node("pt_elem_charges")
	sim_c.try_buy_prestige_node("pt_elem_compound")
	sim_c.try_buy_prestige_node("pt_elem_evo_disc")
	sim_c.try_buy_prestige_node("pt_elem_infusion")
	sim_c.load_incremental_stage(0, 0, 1, false)
	var infused_start: bool = sim_c.player.state.bat_element != VoxelTypes.Element.NONE and sim_c.player.state.bat_elem_swings > 0

	# Fire multiple armored-wall impacts to verify deterministic crit_demolition & armor penetration
	sim_c.grid.clear()
	sim_c.grid.fill_box(0, 0, 0, sim_c.grid.width - 1, 0, sim_c.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_c.grid.fill_box(16, 1, 28, 48, 16, 40, VoxelPalettes.MAT_ARMORED_STEEL)
	sim_c.grid.set_voxel(4, 1, 10, VoxelPalettes.MAT_CORE_MAGENTA)
	sim_c.phase = VoxelTypes.GamePhase.PLAYING
	for bi: int in range(10):
		var b: VoxelTypes.BallState = sim_c.balls[bi]
		b.active = true
		var tw: Vector3 = sim_c.grid.cell_to_world_center(Vector3i(22 + bi * 2, 7, 40))
		b.pos = tw + Vector3(0.0, 0.0, 2.0)
		b.prev_pos = b.pos
		b.speed = 26.0
		b.vel = Vector3(0.0, 0.0, -26.0)
	var armor_rem_before: int = sim_c.grid.remaining_destructible
	var saw_crit: bool = false
	for _t: int in range(35):
		sim_c.phase = VoxelTypes.GamePhase.PLAYING
		for ev: Dictionary in sim_c.step(DT):
			if str(ev.get("type", "")) == "crit_demolition":
				saw_crit = true
	var armor_broken: int = maxi(0, armor_rem_before - sim_c.grid.remaining_destructible)
	_assert(
		infused_start and saw_crit and armor_broken > 0,
		"M7 Live Combat Prestige: pt_elem_infusion start charge, pt_demo_armor (%d armored vox broken) & crit_demolition=%s"
		% [armor_broken, str(saw_crit)]
	)


# ==============================================================================
# 26. Milestone 8 + F6: 5-Slot Boss Equipment, Trophy Museum & Custom .vox Loader
# ==============================================================================
func _test_milestone8_equipment_museum_and_custom_vox() -> void:
	print("--- Milestone 8 + F6: 5-Slot Equipment, Collection Museum & Custom .vox ---")

	# 1) All 18 Equipment items across 5 slots (bat=4, gloves=3, helmet=3, boots=3, backpack=5) + Boss Legendary drop mapping
	var all_eq: Array[Dictionary] = EquipmentSystemScript.get_all_items()
	var expected_slot_counts: Dictionary = {"bat": 4, "gloves": 3, "helmet": 3, "boots": 3, "backpack": 5}
	var slots_ok: bool = true
	for sl: String in ["bat", "gloves", "helmet", "boots", "backpack"]:
		var exp_cnt: int = int(expected_slot_counts.get(sl, 0))
		if EquipmentSystemScript.get_slot_items(sl).size() != exp_cnt:
			slots_ok = false
	var boss_drops_ok: bool = (
		EquipmentSystemScript.get_boss_drop_id("iron_cathedral") == "eq_bat_demo_order"
		and EquipmentSystemScript.get_boss_drop_id("clockwork_colossus") == "eq_gloves_thunderclap"
		and EquipmentSystemScript.get_boss_drop_id("walking_foundry") == "eq_helmet_foremans_crown"
		and EquipmentSystemScript.get_boss_drop_id("frozen_leviathan") == "eq_boots_aftershock"
		and EquipmentSystemScript.get_boss_drop_id("worldbreaker") == "eq_pack_pocket_reactor"
	)
	var sim := GameSim.new()
	sim.load_incremental_stage(0, 0, 1, false)
	var g_rare: bool = sim.economy.grant_equipment("eq_bat_rebar_club")
	var eq_rare: String = sim.economy.get_equipped_item("bat")
	var g_leg: bool = sim.economy.grant_equipment("eq_bat_demo_order")
	var eq_leg: String = sim.economy.get_equipped_item("bat")
	sim.economy.grant_equipment("eq_helmet_foremans_crown")
	sim.economy.grant_equipment("eq_boots_steel_toe")
	var bonuses: Dictionary = sim.economy.get_equipment_bonuses()
	_assert(
		all_eq.size() == 18 and slots_ok and boss_drops_ok
		and g_rare and eq_rare == "eq_bat_rebar_club"
		and g_leg and eq_leg == "eq_bat_demo_order"
		and sim.economy.has_legendary_effect("crew_scrap_35")
		and float(bonuses.get("crew_scrap_mult", 1.0)) >= 1.34
		and sim.economy.cached_move_speed_mult >= 1.09,
		"M8+M12+M22 Equipment Catalog & Passive Gear: 18 items / 5 slots, Boss drop map, rare->legendary auto-equip, Crown +35%% & Cleats +10%%"
	)

	# 2) All 5 Boss Legendary active effects live in GameSim
	# 2a) Demolition Order (explode_every_5th) + 2b) Thunderclap (perfect_chain_lightning)
	var sim_l := GameSim.new()
	sim_l.load_incremental_stage(0, 0, 1, false)
	for lid: String in ["eq_bat_demo_order", "eq_gloves_thunderclap", "eq_helmet_foremans_crown", "eq_boots_aftershock", "eq_pack_pocket_reactor"]:
		sim_l.economy.grant_equipment(lid)
		sim_l.equip_item(lid)
	sim_l.grid.clear()
	sim_l.grid.fill_box(0, 0, 0, sim_l.grid.width - 1, 0, sim_l.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_l.grid.fill_box(18, 1, 34, 46, 14, 44, VoxelPalettes.MAT_BRICK_RED)
	sim_l.grid.set_voxel(4, 1, 10, VoxelPalettes.MAT_CORE_MAGENTA)
	sim_l.phase = VoxelTypes.GamePhase.PLAYING

	# Trigger 6 player ball voxel hits -> 5th hit fires legendary_demo_order
	for bi: int in range(6):
		var b: VoxelTypes.BallState = sim_l.balls[bi]
		b.active = true
		b.last_hit_source = "player"
		b.worker_shot = false
		var tw: Vector3 = sim_l.grid.cell_to_world_center(Vector3i(24 + bi * 3, 6, 44))
		b.pos = tw + Vector3(0.0, 0.0, 1.8)
		b.prev_pos = b.pos
		b.speed = 26.0
		b.vel = Vector3(0.0, 0.0, -26.0)
	var saw_demo_order: bool = false
	for _t: int in range(25):
		sim_l.phase = VoxelTypes.GamePhase.PLAYING
		for ev: Dictionary in sim_l.step(DT):
			if str(ev.get("type", "")) == "legendary_demo_order":
				saw_demo_order = true

	# Trigger SWEET_SPOT bat hit -> fires legendary_thunderclap
	sim_l.weapon_solver.reset()
	sim_l.player.reset(BalanceConfigScript.PLAYER_SPAWN_POS)
	var sc_l: Vector3 = sim_l.player.get_strike_center()
	var b0: VoxelTypes.BallState = sim_l.balls[0]
	b0.active = true
	b0.pos = Vector3(sc_l.x, sc_l.y, sc_l.z - 0.08)
	b0.prev_pos = Vector3(sc_l.x, sc_l.y, sc_l.z - 0.25)
	b0.vel = Vector3(0.0, 0.0, 17.0)
	b0.speed = 17.0
	sim_l.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	sim_l.weapon_solver.phase_timer = sim_l.weapon.active_time
	var saw_thunderclap: bool = false
	for ev: Dictionary in sim_l.step(DT):
		if str(ev.get("type", "")) == "legendary_thunderclap":
			saw_thunderclap = true

	# Trigger jump -> land -> fires legendary_aftershock
	sim_l.player.state.pos = Vector3(0.0, VoxelTypes.APRON_GROUND_Y, 0.5)
	sim_l.player.state.prev_pos = sim_l.player.state.pos
	sim_l.player.state.grounded = true
	sim_l.request_jump()
	var saw_aftershock: bool = false
	for _t: int in range(120):
		sim_l.phase = VoxelTypes.GamePhase.PLAYING
		for ev: Dictionary in sim_l.step(DT):
			if str(ev.get("type", "")) == "legendary_aftershock":
				saw_aftershock = true
		if saw_aftershock:
			break

	# Trigger Pocket Reactor (regen_elem_charges): 8.0s restores +1 bat_elem_swings & primes FIRE
	sim_l.player.state.bat_element = VoxelTypes.Element.NONE
	sim_l.player.state.bat_elem_swings = 0
	for _t: int in range(990): # 8.25s > 8.0s
		sim_l.phase = VoxelTypes.GamePhase.PLAYING
		sim_l.step(DT)
		if sim_l.player.state.bat_elem_swings > 0:
			break
	var reactor_ok: bool = sim_l.player.state.bat_elem_swings >= 1 and sim_l.player.state.bat_element != VoxelTypes.Element.NONE
	_assert(
		saw_demo_order and saw_thunderclap and saw_aftershock and reactor_ok,
		"M8 All 5 Boss Legendaries Active: DemoOrder=%s Thunderclap=%s Aftershock=%s PocketReactor=%s Crown=+35%%"
		% [str(saw_demo_order), str(saw_thunderclap), str(saw_aftershock), str(reactor_ok)]
	)

	# 3) CollectionTracker & get_museum_summary()
	sim_l.economy.collection.record_reaction("THERMAL_SHOCK")
	sim_l.economy.collection.record_material(VoxelPalettes.MAT_CORE_MAGENTA)
	sim_l.economy.collection.record_voxels(500)
	sim_l.economy.collection.record_collapse(120)
	sim_l.economy.collection.record_combo(15)
	sim_l.economy.record_boss_defeat("iron_cathedral", 35.0)
	var mus: Dictionary = sim_l.economy.collection.get_museum_summary(sim_l.economy)
	_assert(
		int((mus["projectiles"] as Dictionary).get("total", 0)) == 27
		and int((mus["reactions"] as Dictionary).get("found", 0)) >= 1
		and int((mus["boss_trophies"] as Dictionary).get("found", 0)) >= 1
		and int((mus["equipment"] as Dictionary).get("found", 0)) >= 5
		and int((mus["records"] as Dictionary).get("lifetime_voxels_destroyed", 0)) >= 500
		and float(mus.get("completion_pct", 0.0)) > 10.0,
		"M8 CollectionTracker & Museum Summary: completion=%.1f%%, trophies=%d/5, gear=%d/10"
		% [float(mus.get("completion_pct", 0.0)), int((mus["boss_trophies"] as Dictionary).get("found", 0)), int((mus["equipment"] as Dictionary).get("found", 0))]
	)

	# 4) F6 CustomStageLoader + GameSim.load_custom_vox_stage_bytes() valid load & invalid rejection
	var legend: Array[Dictionary] = CustomStageLoaderScript.get_material_tag_legend()
	var sample_vox: PackedByteArray = CustomStageLoaderScript.create_sample_custom_vox_bytes()
	var val_ok: Dictionary = CustomStageLoaderScript.validate_vox_bytes(sample_vox)
	var val_bad: Dictionary = CustomStageLoaderScript.validate_vox_bytes("NOT_A_VOX_FILE".to_utf8_buffer())
	var sim_v := GameSim.new()
	sim_v.load_incremental_stage(0, 0, 1, false)
	var load_ok: Dictionary = sim_v.load_custom_vox_stage_bytes(sample_vox, "QA Custom Bastion")
	var vox_cores: int = sim_v.grid.remaining_cores
	var vox_rem: int = sim_v.grid.remaining_destructible
	var load_bad: Dictionary = sim_v.load_custom_vox_stage_bytes(PackedByteArray(), "Bad Stage")
	_assert(
		legend.size() == 10
		and bool(val_ok.get("ok", false))
		and not bool(val_bad.get("ok", true))
		and bool(load_ok.get("ok", false))
		and vox_cores >= 1
		and sim_v.grid.get_mat(0, 0, 0) == VoxelPalettes.MAT_BEDROCK
		and not bool(load_bad.get("ok", true))
		and sim_v.grid.remaining_destructible == vox_rem,
		"F6 CustomStageLoader & GameSim .vox: legend=10, sample loaded (%d cores, %d vox), invalid rejected with 0 grid clobber"
		% [vox_cores, vox_rem]
	)


# ==============================================================================
# Milestone 10: Playable Characters, 4 Weapon Archetypes, Magnus Spin,
# Speed Armor / Resonance Crystal Tactical Bricks & Corridor Power-Ups
# ==============================================================================
func _test_milestone10_characters_weapons_tactical_bricks_and_corridor() -> void:
	# 1) CharacterSystem catalog, Relic + milestone gating & EconomyState integration (0 new currencies)
	var all_chars: Array[Dictionary] = CharacterSystemScript.get_all_characters()
	var sim_c := GameSim.new()
	sim_c.load_incremental_stage(0, 0, 1, false)
	var starter_ok: bool = (
		all_chars.size() == 4
		and sim_c.economy.active_character_id == "slugger"
		and sim_c.economy.is_character_unlocked("slugger")
		and not sim_c.economy.is_character_unlocked("bulldozer")
		and not sim_c.try_unlock_character("bulldozer")
	)
	sim_c.economy.highest_stage_cleared = 5
	sim_c.economy.ledger.grant_raw("relics", 250.0, "test")
	var bull_ok: bool = sim_c.try_unlock_character("bulldozer") and sim_c.economy.active_character_id == "bulldozer"
	var bull_spd: float = sim_c.player.move_speed_mult
	var ace_blocked: bool = not sim_c.try_unlock_character("ace")
	sim_c.economy.highest_stage_cleared = 10
	var ace_ok: bool = sim_c.try_unlock_character("ace") and sim_c.economy.active_character_id == "ace"
	var ace_spd: float = sim_c.player.move_speed_mult
	var alch_blocked: bool = not sim_c.try_unlock_character("alchemist")
	sim_c.economy.total_ascensions = 1
	var alch_ok: bool = sim_c.try_unlock_character("alchemist") and sim_c.economy.active_character_id == "alchemist"
	var alch_charges: int = sim_c.economy.cached_elem_charges
	var alch_echo_mult: float = sim_c.economy.cached_echo_cd_mult
	_assert(
		starter_ok and bull_ok and ace_blocked and ace_ok and alch_blocked and alch_ok
		and absf(bull_spd - 0.88) < 0.02 and absf(ace_spd - 1.12) < 0.02
		and alch_charges == 4 and absf(alch_echo_mult - 0.75) < 0.01
		and CurrencyLedgerScript.IDS.size() == 5,
		"M10 CharacterSystem & Unlock Gating: 4 chars, Bulldozer(0.88x)/Ace(1.12x)/Alchemist(4chg,0.75xEcho), 5 currencies"
	)

	# 2) All 4 Weapon Archetypes live in GameSim
	# 2a) Slugger Bat (+20% Sweet-Spot bonus)
	sim_c.select_character("slugger")
	sim_c.phase = VoxelTypes.GamePhase.PLAYING
	sim_c.weapon_solver.reset()
	sim_c.player.reset(BalanceConfigScript.PLAYER_SPAWN_POS)
	var sc_s: Vector3 = sim_c.player.get_strike_center()
	var bs: VoxelTypes.BallState = sim_c.balls[0]
	bs.active = true
	bs.pos = Vector3(sc_s.x, sc_s.y, sc_s.z - 0.05)
	bs.prev_pos = Vector3(sc_s.x, sc_s.y, sc_s.z - 0.25)
	bs.vel = Vector3(0.0, 0.0, 17.0)
	bs.speed = 17.0
	sim_c.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	sim_c.weapon_solver.phase_timer = sim_c.weapon.active_time
	var slug_dmg: float = 0.0
	for ev: Dictionary in sim_c.step(DT):
		if str(ev.get("type", "")) == "bat_hit":
			slug_dmg = float(ev.get("dmg_mult", 0.0))

	# 2b) Bulldozer Sledge (+2.0 crater bonus, 1.30x armor pen, AoE turret deflect at wide 1.65x offset)
	sim_c.select_character("bulldozer")
	sim_c.hitstop_timer = 0.0
	sim_c.weapon_solver.reset()
	sim_c.player.reset(BalanceConfigScript.PLAYER_SPAWN_POS)
	var sc_b: Vector3 = sim_c.player.get_strike_center()
	var bb: VoxelTypes.BallState = sim_c.balls[0]
	bb.active = true
	bb.pos = Vector3(sc_b.x, sc_b.y, sc_b.z - 0.05)
	bb.prev_pos = Vector3(sc_b.x, sc_b.y, sc_b.z - 0.25)
	bb.vel = Vector3(0.0, 0.0, 17.0)
	bb.speed = 17.0
	var haz: VoxelTypes.HazardOrbState = sim_c.hazards[0]
	haz.active = true
	haz.parried = false
	haz.pos = Vector3(sc_b.x + 3.8, sc_b.y, sc_b.z)
	haz.prev_pos = haz.pos + Vector3(0.0, 0.0, -0.2)
	haz.vel = Vector3(0.0, 0.0, 12.0)
	haz.radius = 0.35
	haz.life = 4.0
	sim_c.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	sim_c.weapon_solver.phase_timer = sim_c.weapon.active_time
	var saw_aoe_parry: bool = false
	var bull_crater_bonus: float = 0.0
	var bull_armor_pen: float = 0.0
	for ev: Dictionary in sim_c.step(DT):
		if str(ev.get("type", "")) == "hazard_parried" and bool(ev.get("aoe_deflect", false)):
			saw_aoe_parry = true
	bull_crater_bonus = bb.crater_bonus
	bull_armor_pen = bb.armor_pen_mult

	# 2c) Ace Racket (3-ball multi-volley in one swing + non-zero Magnus spin_y + 0.55x recovery)
	sim_c.select_character("ace")
	sim_c.hitstop_timer = 0.0
	sim_c.weapon_solver.reset()
	sim_c.player.reset(BalanceConfigScript.PLAYER_SPAWN_POS)
	var sc_a: Vector3 = sim_c.player.get_strike_center()
	for i: int in range(3):
		var ba: VoxelTypes.BallState = sim_c.balls[i]
		ba.active = true
		ba.pos = Vector3(sc_a.x + float(i - 1) * 0.55, sc_a.y, sc_a.z - 0.05)
		ba.prev_pos = ba.pos + Vector3(0.0, 0.0, -0.22)
		ba.vel = Vector3(0.0, 0.0, 16.0)
		ba.speed = 16.0
	sim_c.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	sim_c.weapon_solver.phase_timer = sim_c.weapon.active_time
	var ace_hits: int = 0
	var ace_spin_ok: bool = false
	for ev: Dictionary in sim_c.step(DT):
		if str(ev.get("type", "")) == "bat_hit":
			ace_hits += 1
			if absf(float(ev.get("spin_y", 0.0))) > 1.0:
				ace_spin_ok = true
	var ace_rec_fast: bool = sim_c.weapon.recovery_time < VoxelTypes.WeaponConfig.slugger_bat().recovery_time * 0.65

	# 2d) Alchemist Gauntlets (dual-element primer cycling + 0.75x Echo Clone cooldown)
	sim_c.select_character("alchemist")
	sim_c.hitstop_timer = 0.0
	sim_c.weapon_solver.reset()
	sim_c.player.reset(BalanceConfigScript.PLAYER_SPAWN_POS)
	sim_c.player.state.bat_element = VoxelTypes.Element.NONE
	sim_c.player.state.bat_elem_swings = 0
	var sc_al: Vector3 = sim_c.player.get_strike_center()
	var bal: VoxelTypes.BallState = sim_c.balls[0]
	bal.active = true
	bal.element = VoxelTypes.Element.NONE
	bal.pos = Vector3(sc_al.x, sc_al.y, sc_al.z - 0.05)
	bal.prev_pos = bal.pos + Vector3(0.0, 0.0, -0.22)
	bal.vel = Vector3(0.0, 0.0, 16.0)
	bal.speed = 16.0
	sim_c.weapon_solver.swing_phase = VoxelTypes.SwingPhase.ACTIVE
	sim_c.weapon_solver.phase_timer = sim_c.weapon.active_time
	var alch_ball_elem: int = VoxelTypes.Element.NONE
	var alch_primer_elem: int = VoxelTypes.Element.NONE
	for ev: Dictionary in sim_c.step(DT):
		if str(ev.get("type", "")) == "bat_hit":
			alch_ball_elem = int(ev.get("element", VoxelTypes.Element.NONE))
			alch_primer_elem = int(ev.get("primer_element", VoxelTypes.Element.NONE))
	var alch_echo_st: Dictionary = sim_c.get_echo_clone_state()
	var alch_echo_cd_ok: bool = float(alch_echo_st.get("max_cooldown", 99.0)) <= 6.0
	_assert(
		slug_dmg >= 5.95
		and saw_aoe_parry and bull_crater_bonus >= 1.99 and bull_armor_pen >= 1.29
		and ace_hits == 3 and ace_spin_ok and ace_rec_fast
		and alch_ball_elem != VoxelTypes.Element.NONE and alch_primer_elem != VoxelTypes.Element.NONE
		and alch_ball_elem != alch_primer_elem and sim_c.player.state.bat_element == alch_primer_elem
		and alch_echo_cd_ok,
		"M10 All 4 Weapon Archetypes: Slugger(%.1fx) Sledge(AoE=%s,+%.1fc,%.2fxAP) Ace(%d-volley,spin=%s) Alch(elem=%d->%d,echo=%.2fs)"
		% [slug_dmg, str(saw_aoe_parry), bull_crater_bonus, bull_armor_pen, ace_hits, str(ace_spin_ok), alch_ball_elem, alch_primer_elem, float(alch_echo_st.get("max_cooldown", 0.0))]
	)

	# 3) Rust vs GDScript Magnus Curveball Spin parity (lateral curve + preserved scalar speed)
	var g_spin := VoxelGrid.new()
	g_spin.set_plot_tier(0)
	g_spin.clear()
	g_spin.fill_box(0, 0, 0, g_spin.width - 1, 0, g_spin.depth - 1, VoxelPalettes.MAT_BEDROCK)
	var b_rust := VoxelTypes.BallState.new()
	b_rust.active = true
	b_rust.pos = Vector3(0.0, 5.0, 2.0)
	b_rust.prev_pos = b_rust.pos
	b_rust.speed = 28.0
	b_rust.vel = Vector3(0.0, 0.0, -28.0)
	b_rust.spin_y = 10.0
	var b_gd := VoxelTypes.BallState.new()
	b_gd.active = true
	b_gd.pos = b_rust.pos
	b_gd.prev_pos = b_rust.prev_pos
	b_gd.speed = b_rust.speed
	b_gd.vel = b_rust.vel
	b_gd.spin_y = b_rust.spin_y
	var empty_gates: Array[VoxelTypes.SplitGateState] = []
	var arr_rust: Array[VoxelTypes.BallState] = [b_rust]
	var arr_gd: Array[VoxelTypes.BallState] = [b_gd]
	var p_ref: Vector3 = VoxelTypes.PLAYER_SPAWN_POS
	for _t: int in range(30):
		SweptPhysics.step_balls(arr_rust, g_spin, DT, p_ref, null, empty_gates)
		SweptPhysics.step_ball(b_gd, g_spin, DT, p_ref, null, empty_gates, arr_gd)
	var spin_dx: float = absf(b_rust.pos.x - b_gd.pos.x)
	var spin_spd_ok: bool = absf(b_rust.vel.length() - 28.0) < 0.25 and absf(b_gd.vel.length() - 28.0) < 0.25
	_assert(
		b_rust.pos.x > 0.20 and b_gd.pos.x > 0.20 and spin_dx < 0.05 and spin_spd_ok,
		"M10 Magnus Curveball Rust-vs-GDScript Parity: rust_x=%.3f gd_x=%.3f diff=%.4f spd=%.2f"
		% [b_rust.pos.x, b_gd.pos.x, spin_dx, b_rust.vel.length()]
	)

	# 4) SPEED_ARMOR (MAT=50) & RESONANCE_CRYSTAL (MAT=51) Rust + GDScript Dual-Path Behavior
	var dual_ok: bool = true
	var dual_detail: String = ""
	for use_rust: bool in [true, false]:
		var gt := VoxelGrid.new()
		gt.set_plot_tier(0)
		gt.clear()
		gt.fill_box(0, 0, 0, gt.width - 1, 0, gt.depth - 1, VoxelPalettes.MAT_BEDROCK)
		# Place SPEED_ARMOR block at (24, 6, 40) and RESONANCE_CRYSTAL cluster at (40, 6, 40)
		gt.set_voxel(24, 6, 40, VoxelPalettes.MAT_SPEED_ARMOR)
		gt.fill_box(38, 4, 38, 42, 8, 42, VoxelPalettes.MAT_BRICK_RED)
		gt.set_voxel(40, 6, 42, VoxelPalettes.MAT_RESONANCE_CRYSTAL)

		# 4a) Slow ball (< 34 u/s) hits SPEED_ARMOR -> deflects without breaking
		var b_sa_slow := VoxelTypes.BallState.new()
		b_sa_slow.active = true
		var sa_w: Vector3 = gt.cell_to_world_center(Vector3i(24, 6, 40))
		b_sa_slow.pos = sa_w + Vector3(0.0, 0.0, 1.4)
		b_sa_slow.prev_pos = b_sa_slow.pos
		b_sa_slow.speed = 24.0
		b_sa_slow.vel = Vector3(0.0, 0.0, -24.0)
		var saw_deflect: bool = false
		var b_sa_arr: Array[VoxelTypes.BallState] = [b_sa_slow]
		for _t: int in range(18):
			var evs: Array[Dictionary] = (
				SweptPhysics.step_balls(b_sa_arr, gt, DT, p_ref, null, empty_gates)
				if use_rust else
				SweptPhysics.step_ball(b_sa_slow, gt, DT, p_ref, null, empty_gates, b_sa_arr)
			)
			for ev: Dictionary in evs:
				if str(ev.get("type", "")) == "speed_armor_deflect":
					saw_deflect = true
		var sa_intact: bool = gt.get_mat(24, 6, 40) == VoxelPalettes.MAT_SPEED_ARMOR

		# 4b) Fast ball (>= 34 u/s) hits SPEED_ARMOR -> breaks/damages
		var b_sa_fast := VoxelTypes.BallState.new()
		b_sa_fast.active = true
		b_sa_fast.pos = sa_w + Vector3(0.0, 0.0, 1.4)
		b_sa_fast.prev_pos = b_sa_fast.pos
		b_sa_fast.speed = 40.0
		b_sa_fast.vel = Vector3(0.0, 0.0, -40.0)
		b_sa_fast.dmg_mult = 20.0
		var b_saf_arr: Array[VoxelTypes.BallState] = [b_sa_fast]
		for _t: int in range(15):
			if use_rust:
				SweptPhysics.step_balls(b_saf_arr, gt, DT, p_ref, null, empty_gates)
			else:
				SweptPhysics.step_ball(b_sa_fast, gt, DT, p_ref, null, empty_gates, b_saf_arr)
		var sa_broken: bool = gt.get_mat(24, 6, 40) == 0

		# 4c) Fast ball (> 22 u/s) hits RESONANCE_CRYSTAL -> chimes harmlessly
		var rc_w: Vector3 = gt.cell_to_world_center(Vector3i(40, 6, 42))
		var b_rc_fast := VoxelTypes.BallState.new()
		b_rc_fast.active = true
		b_rc_fast.pos = rc_w + Vector3(0.0, 0.0, 1.4)
		b_rc_fast.prev_pos = b_rc_fast.pos
		b_rc_fast.speed = 32.0
		b_rc_fast.vel = Vector3(0.0, 0.0, -32.0)
		var saw_chime: bool = false
		var b_rcf_arr: Array[VoxelTypes.BallState] = [b_rc_fast]
		for _t: int in range(15):
			var evs: Array[Dictionary] = (
				SweptPhysics.step_balls(b_rcf_arr, gt, DT, p_ref, null, empty_gates)
				if use_rust else
				SweptPhysics.step_ball(b_rc_fast, gt, DT, p_ref, null, empty_gates, b_rcf_arr)
			)
			for ev: Dictionary in evs:
				if str(ev.get("type", "")) == "resonance_chime":
					saw_chime = true
		var rc_intact: bool = gt.get_mat(40, 6, 42) == VoxelPalettes.MAT_RESONANCE_CRYSTAL
		var rem_before_shatter: int = gt.remaining_destructible

		# 4d) Slow/bunted ball (<= 22 u/s) hits RESONANCE_CRYSTAL -> 4.5-vox harmonic shatter!
		var b_rc_slow := VoxelTypes.BallState.new()
		b_rc_slow.active = true
		b_rc_slow.pos = rc_w + Vector3(0.0, 0.0, 1.4)
		b_rc_slow.prev_pos = b_rc_slow.pos
		b_rc_slow.speed = 16.0
		b_rc_slow.vel = Vector3(0.0, 0.0, -16.0)
		var saw_shatter: bool = false
		var b_rcs_arr: Array[VoxelTypes.BallState] = [b_rc_slow]
		for _t: int in range(25):
			var evs: Array[Dictionary] = (
				SweptPhysics.step_balls(b_rcs_arr, gt, DT, p_ref, null, empty_gates)
				if use_rust else
				SweptPhysics.step_ball(b_rc_slow, gt, DT, p_ref, null, empty_gates, b_rcs_arr)
			)
			for ev: Dictionary in evs:
				if str(ev.get("type", "")) == "resonance_shatter":
					saw_shatter = true
		var shattered_cnt: int = rem_before_shatter - gt.remaining_destructible
		var path_ok: bool = saw_deflect and sa_intact and sa_broken and saw_chime and rc_intact and saw_shatter and shattered_cnt >= 20
		if not path_ok:
			dual_ok = false
		dual_detail += "%s(def=%s,brk=%s,chime=%s,shat=%s/%dvox) " % [
			"Rust" if use_rust else "GD", str(saw_deflect and sa_intact), str(sa_broken), str(saw_chime and rc_intact), str(saw_shatter), shattered_cnt
		]
	_assert(dual_ok, "M10 SPEED_ARMOR & RESONANCE_CRYSTAL Dual-Path Parity: %s" % dual_detail.strip_edges())

	# 5) CorridorPowerupSystem (all 5 gates + all 3 parachute crates) + CorridorPowerupView zero-leak check
	var sim_cp := GameSim.new()
	sim_cp.load_incremental_stage(0, 0, 1, false)
	sim_cp.phase = VoxelTypes.GamePhase.PLAYING
	sim_cp.corridor.clear()
	var gate_kinds: Array[int] = [
		VoxelTypes.CorridorGateKind.HOOP_DAMAGE_2X,
		VoxelTypes.CorridorGateKind.HOOP_DAMAGE_4X,
		VoxelTypes.CorridorGateKind.GATE_SPEED_BOOST,
		VoxelTypes.CorridorGateKind.GATE_CHRONO_BRAKE,
		VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE,
	]
	var gates_ok: bool = true
	for gk: int in gate_kinds:
		sim_cp.corridor.clear()
		var elem_arg: int = VoxelTypes.Element.FROST if gk == VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE else VoxelTypes.Element.NONE
		sim_cp.corridor.spawn_gate(gk, Vector3(0.0, 5.0, -4.0), 2.1, elem_arg, 12.0)
		var bg: VoxelTypes.BallState = sim_cp.balls[0]
		bg.active = true
		bg.corridor_dmg_mult = 1.0
		bg.corridor_gate_mask = 0
		bg.element = VoxelTypes.Element.NONE
		bg.pos = Vector3(0.0, 5.0, -2.5)
		bg.prev_pos = bg.pos
		bg.speed = 26.0
		bg.vel = Vector3(0.0, 0.0, -26.0)
		var trig: bool = false
		for _t: int in range(20):
			for ev: Dictionary in sim_cp.step(DT):
				if str(ev.get("type", "")) == "corridor_gate_triggered" and int(ev.get("kind", -1)) == gk:
					trig = true
			if trig:
				break
		if not trig:
			gates_ok = false
		elif gk == VoxelTypes.CorridorGateKind.HOOP_DAMAGE_2X and bg.corridor_dmg_mult < 1.99:
			gates_ok = false
		elif gk == VoxelTypes.CorridorGateKind.HOOP_DAMAGE_4X and bg.corridor_dmg_mult < 3.99:
			gates_ok = false
		elif gk == VoxelTypes.CorridorGateKind.GATE_SPEED_BOOST and bg.speed < 35.5:
			gates_ok = false
		elif gk == VoxelTypes.CorridorGateKind.GATE_CHRONO_BRAKE and bg.speed > 19.5:
			gates_ok = false
		elif gk == VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE and bg.element != VoxelTypes.Element.FROST:
			gates_ok = false

	var crates_ok: bool = true
	for ck: int in [
		VoxelTypes.ParachuteCrateKind.CRATE_SCRAP_BURST,
		VoxelTypes.ParachuteCrateKind.CRATE_ELEM_REFILL,
		VoxelTypes.ParachuteCrateKind.CRATE_SUPER_REACH,
	]:
		sim_cp.corridor.clear()
		var p_before: float = sim_cp.economy.scrap
		sim_cp.player.state.bat_element = VoxelTypes.Element.NONE
		sim_cp.player.state.bat_elem_swings = 0
		var spawn_evs: Array[Dictionary] = []
		sim_cp.corridor.spawn_crate(ck, sim_cp.player.state.pos + Vector3(0.0, 1.0, 0.0), 12.0, spawn_evs)
		var got_c: bool = false
		for ev: Dictionary in sim_cp.step(DT):
			if str(ev.get("type", "")) == "parachute_crate_collected" and int(ev.get("kind", -1)) == ck:
				got_c = true
		if not got_c:
			crates_ok = false
		elif ck == VoxelTypes.ParachuteCrateKind.CRATE_SCRAP_BURST and sim_cp.economy.scrap <= p_before:
			crates_ok = false
		elif ck == VoxelTypes.ParachuteCrateKind.CRATE_ELEM_REFILL and sim_cp.player.state.bat_elem_swings < 6:
			crates_ok = false
		elif ck == VoxelTypes.ParachuteCrateKind.CRATE_SUPER_REACH and sim_cp.corridor.get_super_reach_bonus() <= 0.0:
			crates_ok = false

	# CorridorPowerupView snapshot sync & clean free
	sim_cp.corridor.clear()
	sim_cp.corridor.spawn_gate(VoxelTypes.CorridorGateKind.HOOP_DAMAGE_4X, Vector3(-2.0, 5.0, -5.0))
	sim_cp.corridor.spawn_gate(VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE, Vector3(2.0, 5.0, -6.0), 2.0, VoxelTypes.Element.LIGHTNING)
	var dummy_evs: Array[Dictionary] = []
	sim_cp.corridor.spawn_crate(VoxelTypes.ParachuteCrateKind.CRATE_SUPER_REACH, Vector3(0.0, 8.0, 2.0), 10.0, dummy_evs)
	var cp_view: Node3D = CorridorPowerupViewScript.new()
	cp_view.sync_from_snapshot(sim_cp.corridor.get_snapshot(), 0.016)
	var view_ok: bool = cp_view.get_active_gate_count() == 2 and cp_view.get_active_crate_count() == 1
	cp_view.clear()
	view_ok = view_ok and cp_view.get_active_gate_count() == 0 and cp_view.get_active_crate_count() == 0
	cp_view.free()
	_assert(
		gates_ok and crates_ok and view_ok,
		"M10 CorridorPowerupSystem & View: all 5 gates=%s, all 3 parachute crates=%s, CorridorPowerupView sync/clear=%s"
		% [str(gates_ok), str(crates_ok), str(view_ok)]
	)

	# 6) M10 Stage Tactical Brick Placement (Stages 2..6, Procedural SHA-256 parity & Boss flanks)
	var stages_tac_ok: bool = true
	var g_st := VoxelGrid.new()
	var stage_tier_pairs: Array[Array] = [[2, 1], [3, 1], [4, 2], [5, 2], [6, 3]]
	for pair: Array in stage_tier_pairs:
		var s_idx: int = int(pair[0])
		var tier_s: int = int(pair[1])
		g_st.set_plot_tier(tier_s)
		StageBuilder.build_incremental_stage(s_idx, tier_s, 1, g_st)
		var sa_cnt: int = 0
		var rc_cnt: int = 0
		for mi: int in range(g_st.materials.size()):
			var mat: int = g_st.materials[mi]
			if mat == VoxelPalettes.MAT_SPEED_ARMOR:
				sa_cnt += 1
			elif mat == VoxelPalettes.MAT_RESONANCE_CRYSTAL:
				rc_cnt += 1
		if sa_cnt < 4 or rc_cnt < 4 or g_st.remaining_cores < 1:
			stages_tac_ok = false

	# Procedural determinism + tactical bricks
	var g_p1 := VoxelGrid.new()
	var g_p2 := VoxelGrid.new()
	g_p1.set_plot_tier(1)
	g_p2.set_plot_tier(1)
	ProceduralStageBuilderScript.build_procedural_stage(g_p1, 20261223, 1, 2)
	ProceduralStageBuilderScript.build_procedural_stage(g_p2, 20261223, 1, 2)
	var proc_sa: int = 0
	var proc_rc: int = 0
	for mi: int in range(g_p1.materials.size()):
		var mat: int = g_p1.materials[mi]
		if mat == VoxelPalettes.MAT_SPEED_ARMOR:
			proc_sa += 1
		elif mat == VoxelPalettes.MAT_RESONANCE_CRYSTAL:
			proc_rc += 1
	var proc_det_ok: bool = (
		g_p1.materials == g_p2.materials
		and proc_sa >= 4 and proc_rc >= 4 and g_p1.remaining_cores >= 1
	)

	# Boss Megastructure tactical flanks
	var g_boss := VoxelGrid.new()
	g_boss.set_plot_tier(2)
	BossStageBuilderScript.build_boss_stage(g_boss, "iron_cathedral", 2, 2)
	var boss_sa: int = 0
	var boss_rc: int = 0
	for mi: int in range(g_boss.materials.size()):
		var mat: int = g_boss.materials[mi]
		if mat == VoxelPalettes.MAT_SPEED_ARMOR:
			boss_sa += 1
		elif mat == VoxelPalettes.MAT_RESONANCE_CRYSTAL:
			boss_rc += 1
	var boss_tac_ok: bool = boss_sa >= 4 and boss_rc >= 4 and g_boss.remaining_cores >= 1
	_assert(
		stages_tac_ok and proc_det_ok and boss_tac_ok,
		"M10 Stage Tactical Clusters: stages 2..6=%s, procedural det/clusters=%s (SA=%d RC=%d), boss flanks=%s (SA=%d RC=%d)"
		% [str(stages_tac_ok), str(proc_det_ok), proc_sa, proc_rc, str(boss_tac_ok), boss_sa, boss_rc]
	)


# ==============================================================================
# Milestone 11: Teardown Physics Toys (Rocket Tanks, Wrecking Cranes, Copper
# Conduits), Crushing Collapse, FallingBodyPool & BiomeAtmosphere
# ==============================================================================
func _test_milestone11_demo_props_crushing_collapse_and_atmosphere() -> void:
	# 1) Pressurized Rocket Fuel Tanks (MAT_ROCKET_TANK = 52): launch -> 1.2s tunnel -> r=6.0 detonate
	var sim_r := GameSim.new()
	sim_r.load_incremental_stage(0, 0, 1, false)
	sim_r.grid.clear()
	sim_r.grid.fill_box(0, 0, 0, sim_r.grid.width - 1, 0, sim_r.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_r.grid.fill_box(22, 1, 14, 42, 16, 44, VoxelPalettes.MAT_BRICK_RED)
	sim_r.grid.set_voxel(4, 1, 8, VoxelPalettes.MAT_CORE_MAGENTA)
	sim_r.grid.set_voxel(32, 8, 44, VoxelPalettes.MAT_ROCKET_TANK)
	sim_r.phase = VoxelTypes.GamePhase.PLAYING
	var rem_r0: int = sim_r.grid.remaining_destructible
	var rocket_pos: Vector3 = sim_r.grid.cell_to_world_center(Vector3i(32, 8, 44))
	var launch_evs: Array[Dictionary] = []
	var rid: int = sim_r.demo_props.launch_rocket_tank(rocket_pos, Vector3(0.0, 0.0, -1.0), launch_evs)
	var saw_launch: bool = (rid >= 0 and not launch_evs.is_empty() and str(launch_evs[0].get("type", "")) == "rocket_tank_launch")
	var saw_detonate: bool = false
	var det_destroyed: int = 0
	for _t: int in range(165): # 1.375s > 1.2s flight duration
		for ev: Dictionary in sim_r.step(DT):
			if str(ev.get("type", "")) == "rocket_tank_detonate":
				saw_detonate = true
				det_destroyed = int(ev.get("destroyed_count", 0))
	var total_r_vox: int = rem_r0 - sim_r.grid.remaining_destructible
	_assert(
		VoxelPalettes.MAT_ROCKET_TANK == 52 and saw_launch and saw_detonate and det_destroyed >= 30 and total_r_vox >= 100,
		"M11 Rocket Fuel Tank: launch=%s detonate=%s det_vox=%d total_vox=%d"
		% [str(saw_launch), str(saw_detonate), det_destroyed, total_r_vox]
	)

	# 2) Suspended Wrecking Cranes (MAT_CRANE_CABLE = 53): scan_stage_props -> sever -> 1.4s pendulum smash
	var sim_c := GameSim.new()
	sim_c.load_incremental_stage(0, 0, 1, false)
	sim_c.grid.clear()
	sim_c.grid.fill_box(0, 0, 0, sim_c.grid.width - 1, 0, sim_c.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_c.grid.fill_box(22, 1, 20, 44, 16, 40, VoxelPalettes.MAT_CONCRETE)
	sim_c.grid.set_voxel(4, 1, 8, VoxelPalettes.MAT_CORE_MAGENTA)
	# Vertical 6-cell crane cable column overhanging masonry wall
	sim_c.grid.fill_box(20, 12, 30, 20, 18, 30, VoxelPalettes.MAT_CRANE_CABLE)
	var found_cranes: int = sim_c.demo_props.scan_stage_props(sim_c.grid)
	sim_c.phase = VoxelTypes.GamePhase.PLAYING
	var rem_c0: int = sim_c.grid.remaining_destructible
	# Sever one cable cell -> step through 1.5s damped pendulum swing
	sim_c.grid.damage_cell(Vector3i(20, 15, 30), 99, true)
	var saw_snap: bool = false
	var smash_count: int = 0
	for _t: int in range(195):
		for ev: Dictionary in sim_c.step(DT):
			var et: String = str(ev.get("type", ""))
			if et == "crane_cable_snap":
				saw_snap = true
			elif et == "crane_pendulum_smash":
				smash_count += 1
	var crane_vox: int = rem_c0 - sim_c.grid.remaining_destructible
	_assert(
		VoxelPalettes.MAT_CRANE_CABLE == 53 and found_cranes == 1 and saw_snap and smash_count >= 2 and crane_vox >= 40,
		"M11 Wrecking Crane: scanned=%d snap=%s smashes=%d destroyed=%d"
		% [found_cranes, str(saw_snap), smash_count, crane_vox]
	)

	# 3) Copper Electrical Conduits (MAT_COPPER_CONDUIT = 54): Lightning BFS surge detonates explosives & cracks masonry
	var sim_e := GameSim.new()
	sim_e.load_incremental_stage(0, 0, 1, false)
	sim_e.grid.clear()
	sim_e.grid.fill_box(0, 0, 0, sim_e.grid.width - 1, 0, sim_e.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_e.grid.set_voxel(4, 1, 8, VoxelPalettes.MAT_CORE_MAGENTA)
	sim_e.grid.fill_box(24, 6, 34, 35, 6, 34, VoxelPalettes.MAT_COPPER_CONDUIT) # 12 connected copper cells
	sim_e.grid.fill_box(24, 5, 34, 35, 5, 34, VoxelPalettes.MAT_BRICK_RED)      # adjacent masonry
	sim_e.grid.set_voxel(36, 6, 34, VoxelPalettes.MAT_ROCKET_TANK)              # adjacent rocket tank explosive
	var surge_evs: Array[Dictionary] = []
	var surge_res: Dictionary = sim_e.demo_props.trigger_conduit_surge(sim_e, Vector3i(24, 6, 34), surge_evs)
	var saw_surge_ev: bool = false
	var saw_chained_rocket: bool = false
	for ev: Dictionary in surge_evs:
		var et: String = str(ev.get("type", ""))
		if et == "conduit_surge":
			saw_surge_ev = true
		elif et == "rocket_tank_launch":
			saw_chained_rocket = true
	_assert(
		VoxelPalettes.MAT_COPPER_CONDUIT == 54
		and saw_surge_ev and saw_chained_rocket
		and int(surge_res.get("cell_count", 0)) == 12
		and int(surge_res.get("explosives_triggered", 0)) >= 1
		and int(surge_res.get("masonry_cracked", 0)) >= 10,
		"M11 Copper Conduit Lightning BFS: cells=%d exp=%d masonry=%d chained_rocket=%s"
		% [int(surge_res.get("cell_count", 0)), int(surge_res.get("explosives_triggered", 0)), int(surge_res.get("masonry_cracked", 0)), str(saw_chained_rocket)]
	)

	# 4) Crushing Collapse (GameSim.apply_collapse_crush_impact + FallingBodyPool structure vs floor detection)
	var sim_cr := GameSim.new()
	sim_cr.load_incremental_stage(0, 0, 1, false)
	sim_cr.grid.clear()
	sim_cr.grid.fill_box(0, 0, 0, sim_cr.grid.width - 1, 0, sim_cr.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_cr.grid.fill_box(24, 1, 28, 38, 6, 38, VoxelPalettes.MAT_BRICK_RED)
	sim_cr.grid.set_voxel(4, 1, 8, VoxelPalettes.MAT_CORE_MAGENTA)
	var crush_pos: Vector3 = sim_cr.grid.cell_to_world_center(Vector3i(31, 6, 33))
	var light_res: Dictionary = sim_cr.apply_collapse_crush_impact(crush_pos, 20) # < 28 threshold -> ignored
	var heavy_res: Dictionary = sim_cr.apply_collapse_crush_impact(crush_pos, 100) # >= 28 -> r=2.80 crater
	var saw_crush_ev: bool = false
	for ev: Dictionary in sim_cr.step(DT):
		if str(ev.get("type", "")) == "collapse_crush":
			saw_crush_ev = true

	# FallingBodyPool: M14 Stage 1 Hinge Topple (collapse_creak + collapse_topple_dust) -> Stage 2 crush on structure vs bare floor
	var pool: Node3D = FallingBodyPoolScript.new()
	var g_fb := VoxelGrid.new()
	g_fb.set_plot_tier(0)
	g_fb.clear()
	g_fb.fill_box(0, 0, 0, g_fb.width - 1, 0, g_fb.depth - 1, VoxelPalettes.MAT_BEDROCK)
	g_fb.fill_box(22, 1, 24, 42, 4, 42, VoxelPalettes.MAT_BRICK_RED)
	var struct_top: Vector3 = g_fb.cell_to_world_center(Vector3i(31, 4, 33))
	var pts_h := PackedVector3Array()
	var cols_h := PackedColorArray()
	for k: int in range(36):
		pts_h.append(struct_top + Vector3(0.0, 4.5 + float(k % 3) * 0.25, 0.0))
		cols_h.append(Color.ORANGE_RED)
	pool.spawn_from_collapse_event({
		"pos": struct_top + Vector3(0.0, 4.5, 0.0), "count": 36,
		"dominant_mat": VoxelTypes.AudioMaterial.STONE, "spread_x": 1.4,
		"positions": pts_h, "colors": cols_h, "mesh_arrays": [], "core_cells": PackedInt32Array(),
	}, struct_top)
	var saw_creak: bool = false
	var saw_topple_dust: bool = false
	var heavy_crushed: bool = false
	for _t: int in range(300):
		for ev: Dictionary in pool.step(g_fb, DT):
			var et: String = str(ev.get("type", ""))
			if et == "collapse_creak":
				saw_creak = true
			elif et == "collapse_topple_dust":
				saw_topple_dust = true
			elif et == "collapse_impact" and bool(ev.get("crushes_structure", false)):
				heavy_crushed = true
		if heavy_crushed:
			break

	# Bare bedrock floor impact with heavy chunk -> crushes_structure must stay false
	var floor_pos: Vector3 = g_fb.cell_to_world_center(Vector3i(10, 1, 10))
	var pts_f := PackedVector3Array()
	var cols_f := PackedColorArray()
	for k: int in range(36):
		pts_f.append(floor_pos + Vector3(0.0, 4.5 + float(k % 3) * 0.25, 0.0))
		cols_f.append(Color.GRAY)
	pool.spawn_from_collapse_event({
		"pos": floor_pos + Vector3(0.0, 4.5, 0.0), "count": 36,
		"dominant_mat": VoxelTypes.AudioMaterial.STONE, "spread_x": 1.4,
		"positions": pts_f, "colors": cols_f, "mesh_arrays": [], "core_cells": PackedInt32Array(),
	}, floor_pos)
	var floor_impact_seen: bool = false
	var floor_crushed: bool = false
	for _t: int in range(300):
		for ev: Dictionary in pool.step(g_fb, DT):
			if str(ev.get("type", "")) == "collapse_impact":
				floor_impact_seen = true
				if bool(ev.get("crushes_structure", false)):
					floor_crushed = true
		if floor_impact_seen:
			break
	pool.free()
	_assert(
		not bool(light_res.get("crushed", true))
		and bool(heavy_res.get("crushed", false))
		and int(heavy_res.get("destroyed_count", 0)) >= 20
		and saw_crush_ev and saw_creak and saw_topple_dust and heavy_crushed and floor_impact_seen and not floor_crushed,
		"M11+M14 Crushing Collapse & Hinge Topple: light=ignored heavy=%dvox creak=%s dust=%s structCrush=%s floorCrush=%s"
		% [int(heavy_res.get("destroyed_count", 0)), str(saw_creak), str(saw_topple_dust), str(heavy_crushed), str(floor_crushed)]
	)

	# 5) BiomeAtmosphere (all 5 biomes + Clockwork Gorge lightning) & DemoPropsView snapshot sync (0 leaks)
	var atmo: Node3D = BiomeAtmosphereScript.new()
	var env := Environment.new()
	var sky_m := ProceduralSkyMaterial.new()
	var k_lt := DirectionalLight3D.new()
	var r_lt := DirectionalLight3D.new()
	atmo.setup(env, sky_m, k_lt, r_lt)
	var all_biomes_ok: bool = true
	for bid: int in [
		VoxelTypes.BiomeId.GOLDEN_VIADUCT,
		VoxelTypes.BiomeId.INDUSTRIAL_DEPOT,
		VoxelTypes.BiomeId.NORDIC_FROSTSPIRE,
		VoxelTypes.BiomeId.CLOCKWORK_GORGE,
		VoxelTypes.BiomeId.SUNSET_FORTRESS,
	]:
		atmo.apply_biome(bid)
		if atmo.get_current_biome() != bid:
			all_biomes_ok = false
	atmo.apply_biome(VoxelTypes.BiomeId.CLOCKWORK_GORGE)
	atmo._flash_cd = 0.01
	atmo.tick(0.05)
	atmo.tick(0.05)
	var gorge_flash_ok: bool = r_lt.light_energy > 0.45
	atmo.free()
	k_lt.free()
	r_lt.free()

	var dp_view: Node3D = DemoPropsViewScript.new()
	var fake_snap: Dictionary = {
		"rockets": [{"id": 0, "active": true, "pos": Vector3(0.0, 6.0, -14.0), "vel": Vector3(0.0, 2.0, -20.0), "dir": Vector3.FORWARD, "ttl": 0.9, "max_ttl": 1.2}],
		"cranes": [{"id": 0, "active": true, "snapped": true, "settled": false, "pivot": Vector3(0.0, 14.0, -16.0), "bob_pos": Vector3(3.0, 9.0, -16.0), "cable_length": 5.8, "swing_dir": Vector3.RIGHT, "angle": 0.5, "ttl": 0.8, "max_ttl": 1.4}],
		"surges": [{"id": 0, "active": true, "pos": Vector3(2.0, 5.0, -15.0), "from_pos": Vector3(-2.0, 5.0, -15.0), "progress": 0.5, "ttl": 0.3}],
	}
	dp_view.sync_from_snapshot(fake_snap, 0.016)
	var dpv_ok: bool = dp_view.get_active_rocket_count() == 1 and dp_view.get_active_crane_count() == 1 and dp_view.get_active_surge_count() >= 1
	dp_view.clear()
	dpv_ok = dpv_ok and dp_view.get_active_rocket_count() == 0 and dp_view.get_active_crane_count() == 0 and dp_view.get_active_surge_count() == 0
	dp_view.free()
	_assert(
		all_biomes_ok and gorge_flash_ok and dpv_ok,
		"M11 BiomeAtmosphere (5 biomes + Clockwork flash=%s) & DemoPropsView sync/clear=%s verified (0 leaks)"
		% [str(gorge_flash_ok), str(dpv_ok)]
	)

	# 6) M11 Stage Interactive Toy Placement (Stages 1..6, Procedural SHA-256 determinism & Boss flanks)
	var dp_scan := DemoPropsSystemScript.new()
	var st_toys_ok: bool = true
	var g_m11 := VoxelGrid.new()
	for pair: Array in [[1, 0], [2, 1], [3, 1], [4, 2], [5, 2], [6, 3]]:
		var s_i: int = int(pair[0])
		var t_i: int = int(pair[1])
		g_m11.set_plot_tier(t_i)
		StageBuilder.build_incremental_stage(s_i, t_i, 1, g_m11)
		var r_cnt: int = 0
		var c_cnt: int = 0
		for mi: int in range(g_m11.materials.size()):
			var mv: int = g_m11.materials[mi]
			if mv == VoxelPalettes.MAT_ROCKET_TANK:
				r_cnt += 1
			elif mv == VoxelPalettes.MAT_COPPER_CONDUIT:
				c_cnt += 1
		var cranes_found: int = dp_scan.scan_stage_props(g_m11)
		if r_cnt < 1 or c_cnt < 4 or cranes_found < 1 or g_m11.remaining_cores < 1:
			st_toys_ok = false

	var g_mp1 := VoxelGrid.new()
	var g_mp2 := VoxelGrid.new()
	g_mp1.set_plot_tier(1)
	g_mp2.set_plot_tier(1)
	ProceduralStageBuilderScript.build_procedural_stage(g_mp1, 20261224, 1, 2)
	ProceduralStageBuilderScript.build_procedural_stage(g_mp2, 20261224, 1, 2)
	var mp_cranes: int = dp_scan.scan_stage_props(g_mp1)
	var mp_rk: int = 0
	var mp_cu: int = 0
	for mi: int in range(g_mp1.materials.size()):
		var mv: int = g_mp1.materials[mi]
		if mv == VoxelPalettes.MAT_ROCKET_TANK:
			mp_rk += 1
		elif mv == VoxelPalettes.MAT_COPPER_CONDUIT:
			mp_cu += 1
	var mp_ok: bool = (g_mp1.materials == g_mp2.materials and mp_rk >= 2 and mp_cu >= 4 and mp_cranes >= 2)

	var g_mb := VoxelGrid.new()
	g_mb.set_plot_tier(2)
	BossStageBuilderScript.build_boss_stage(g_mb, "iron_cathedral", 2, 2)
	var mb_cranes: int = dp_scan.scan_stage_props(g_mb)
	var mb_rk: int = 0
	var mb_cu: int = 0
	for mi: int in range(g_mb.materials.size()):
		var mv: int = g_mb.materials[mi]
		if mv == VoxelPalettes.MAT_ROCKET_TANK:
			mb_rk += 1
		elif mv == VoxelPalettes.MAT_COPPER_CONDUIT:
			mb_cu += 1
	var mb_ok: bool = (mb_rk >= 2 and mb_cu >= 4 and mb_cranes >= 2 and g_mb.remaining_cores >= 1)
	_assert(
		st_toys_ok and mp_ok and mb_ok,
		"M11 Stage Demo Toys: stages 1..6=%s, proc det/toys=%s (rk=%d cu=%d cr=%d), boss=%s (rk=%d cu=%d cr=%d)"
		% [str(st_toys_ok), str(mp_ok), mp_rk, mp_cu, mp_cranes, str(mb_ok), mb_rk, mb_cu, mb_cranes]
	)


# ==============================================================================
# Milestone 12: Void 6th Evolution Tree, Void Mantle, 5 Mastery Trials & DPS Dummy
# ==============================================================================
func _test_milestone12_void_tree_mastery_trials_and_dps_dummy() -> void:
	# 1) Void 6th Evolution Tree (Singularity, Event Horizon, Black Hole Devourer) + Void Mantle Legendary
	var sim_v := GameSim.new()
	sim_v.load_incremental_stage(0, 0, 1, false)
	sim_v.economy.scrap = 1e14
	sim_v.economy.run_scrap = 1e14
	sim_v.economy.lifetime_scrap = 1e14
	sim_v.economy.add_core_shards(500)
	sim_v.economy.record_stage_clear(2, 0)
	sim_v.economy.ledger.grant_raw("essence", 1e6, "test")
	sim_v.economy.levels["elem_void_unlock"] = 1
	sim_v.economy.recompute_stats()
	var u_v1: bool = sim_v.try_unlock_evolution("void_singularity")
	var u_v2: bool = sim_v.try_unlock_evolution("void_event_horizon")
	var u_v3: bool = sim_v.try_unlock_evolution("void_devourer")
	var mantle_ok: bool = (
		sim_v.economy.grant_equipment("void_mantle")
		and sim_v.equip_item("void_mantle")
		and sim_v.economy.cached_void_max_wells_bonus == 1
		and absf(sim_v.economy.cached_void_implode_mult - 1.25) < 0.01
	)

	# Test live VoidWellSystem: 4 primary wells with void_mantle + Singularity radius/crush + Event Horizon 1.18x boost + Devourer 2 echo wells
	var g_v := VoxelGrid.new()
	g_v.set_plot_tier(0)
	g_v.clear()
	g_v.fill_box(0, 0, 0, g_v.width - 1, 0, g_v.depth - 1, VoxelPalettes.MAT_BEDROCK)
	g_v.fill_box(10, 1, 16, 54, 14, 42, VoxelPalettes.MAT_BRICK_RED)
	var vw := VoidWellSystemScript.new()
	# Spawn 4 well-separated primary wells with extra_max_wells=1 -> all 4 stay active simultaneously
	var w_evs: Array[Dictionary] = []
	w_evs.append_array(vw.spawn(g_v, Vector3(-10.0, 5.0, -16.0), Vector3i(12, 5, 28), 1, false, 1.0, "void_singularity", 1, 1.25))
	w_evs.append_array(vw.spawn(g_v, Vector3(-3.0, 5.0, -16.0), Vector3i(24, 5, 28), 1, false, 1.0, "void_event_horizon", 1, 1.25))
	w_evs.append_array(vw.spawn(g_v, Vector3(4.0, 5.0, -16.0), Vector3i(38, 5, 28), 1, false, 1.0, "void_devourer", 1, 1.25))
	w_evs.append_array(vw.spawn(g_v, Vector3(11.0, 5.0, -16.0), Vector3i(50, 5, 28), 1, false, 1.0, "void_singularity", 1, 1.25))
	var four_wells_ok: bool = (vw.get_active_count() == 4)

	# Event Horizon outbound ball acceleration (1.18x preserving outbound vel.z < 0)
	var b_eh := VoxelTypes.BallState.new()
	b_eh.active = true
	b_eh.pos = Vector3(-3.0, 5.0, -14.8)
	b_eh.prev_pos = b_eh.pos + Vector3(0.0, 0.0, 0.5)
	b_eh.speed = 24.0
	b_eh.vel = Vector3(0.0, 0.0, -24.0)
	var b_eh_arr: Array[VoxelTypes.BallState] = [b_eh]
	vw.step(g_v, b_eh_arr, DT)
	var eh_boost_ok: bool = b_eh.speed >= 27.5 and b_eh.vel.z < -1.0

	# Devourer implosion -> spawns 2 echo wells + emits void_devourer_echo
	var vw_dev := VoidWellSystemScript.new()
	vw_dev.spawn(g_v, Vector3(0.0, 6.0, -16.0), Vector3i(32, 6, 28), 1, false, 1.0, "void_devourer", 1, 1.25)
	var saw_dev_echo: bool = false
	var saw_echo_wells: bool = false
	var empty_balls_v: Array[VoxelTypes.BallState] = []
	for _t: int in range(600):
		var evs_d: Array[Dictionary] = vw_dev.step(g_v, empty_balls_v, 0.05)
		for ev: Dictionary in evs_d:
			if str(ev.get("type", "")) == "void_devourer_echo":
				saw_dev_echo = true
		if saw_dev_echo:
			if vw_dev.get_active_count() >= 2:
				saw_echo_wells = true
			break
	_assert(
		u_v1 and u_v2 and u_v3 and mantle_ok and four_wells_ok and eh_boost_ok and saw_dev_echo and saw_echo_wells
		and CurrencyLedgerScript.IDS.size() == 5,
		"M12 Void 6th Tree & Void Mantle: unlock=3/3 mantle=%s 4wells=%s EH_spd=%.2f devourer_echo=%s/%s (5 currencies)"
		% [str(mantle_ok), str(four_wells_ok), b_eh.speed, str(saw_dev_echo), str(saw_echo_wells)]
	)

	# 2) All 5 Ascension Mastery Trials: pre-Asc lock, rulesets & permanent Perk multipliers surviving Ascension
	var all_trials: Array[Dictionary] = MasteryTrialStateScript.get_all_trials()
	var sim_tr := GameSim.new()
	sim_tr.load_incremental_stage(0, 0, 1, false)
	var mc_tr := GameModeControllerScript.new()
	var pre_asc_blocked: bool = not bool(mc_tr.enter_mastery_trial(sim_tr, "trial_lone_slugger").get("ok", true))
	sim_tr.economy.total_ascensions = 1
	var rules_ok: bool = true
	for tid: String in MasteryTrialStateScript.VALID_TRIAL_IDS:
		var er: Dictionary = mc_tr.enter_mastery_trial(sim_tr, tid)
		if not bool(er.get("ok", false)) or not sim_tr.trials.active:
			rules_ok = false
		if tid == "trial_lone_slugger" and not sim_tr.trials.is_no_crew():
			rules_ok = false
		elif tid == "trial_one_ball" and sim_tr.trials.get_max_balls_cap() != 1:
			rules_ok = false
		elif tid == "trial_zero_g" and absf(sim_tr.get_active_modifier_gravity_mult() - 0.55) > 0.02:
			rules_ok = false
		elif tid == "trial_blitz_90" and (sim_tr.trials.stages_required != 2 or absf(sim_tr.trials.time_limit_sec - 90.0) > 0.1):
			rules_ok = false
		elif tid == "trial_velocity_acoustics" and not sim_tr.trials.velocity_acoustics:
			rules_ok = false
		mc_tr.complete_mastery_trial_and_exit(sim_tr, tid)

	var tb: Dictionary = sim_tr.economy.get_trial_bonuses()
	sim_tr.economy.lifetime_scrap = 1e9
	sim_tr.economy.run_scrap = 1e9
	var asc_tr: Dictionary = sim_tr.economy.perform_ascension()
	_assert(
		all_trials.size() == 5 and pre_asc_blocked and rules_ok
		and sim_tr.economy.trials_completed.size() == 5
		and absf(float(tb.get("manual_swing_mult", 0.0)) - 1.35) < 0.01
		and absf(float(tb.get("sweet_spot_scrap_mult", 0.0)) - 1.20) < 0.01
		and absf(float(tb.get("crater_radius_mult", 0.0)) - 1.15) < 0.01
		and absf(float(tb.get("permit_gain_mult", 0.0)) - 1.15) < 0.01
		and absf(float(tb.get("reaction_power_mult", 0.0)) - 1.20) < 0.01
		and bool(asc_tr.get("ok", false)) and sim_tr.economy.trials_completed.size() == 5,
		"M12 All 5 Mastery Trials: preAscBlocked=%s rules=%s all5Perks=(1.35/1.20/1.15/1.15/1.20x) surviveAsc=true"
		% [str(pre_asc_blocked), str(rules_ok)]
	)

	# 3) DpsDummySim rolling DPS/recoil/regen + Clubhouse3dView zero-leak lifecycle
	var sim_d := GameSim.new()
	sim_d.load_incremental_stage(0, 0, 1, false)
	sim_d.dps_dummy.reset_stats()
	var h1: Dictionary = sim_d.dps_dummy.hit_dummy(sim_d, 0.0, true)
	sim_d.dps_dummy.step(0.25)
	var h2: Dictionary = sim_d.dps_dummy.hit_dummy(sim_d, 1.0, true)
	var snap_d: Dictionary = sim_d.dps_dummy.get_snapshot()
	var hp_after_hit: float = float(snap_d["hp"])
	sim_d.dps_dummy.step(0.5)
	var snap_after: Dictionary = sim_d.dps_dummy.get_snapshot()
	var ch3d: Node3D = Clubhouse3dViewScript.new()
	ch3d.set_active(true, sim_d)
	ch3d.step_orbit(0.05, Vector2(12.0, -4.0), 1.0)
	ch3d.sync_dummy(snap_after)
	var ch3d_ok: bool = ch3d.visible
	ch3d.set_active(false, sim_d)
	ch3d_ok = ch3d_ok and not ch3d.visible
	ch3d.free()
	_assert(
		float(h2["damage"]) > float(h1["damage"]) * 3.0
		and float(snap_d["dps_1s"]) > 0.0 and float(snap_d["peak_dps"]) >= float(snap_d["dps_1s"])
		and int(snap_d["total_hits"]) == 2
		and float(snap_after["recoil"]) < 1.0 and float(snap_after["hp"]) > hp_after_hit
		and ch3d_ok,
		"M12 DpsDummySim & Clubhouse3dView: dmg1=%.1f dmg2=%.1f peakDPS=%.1f regen/recoil=true ch3d=%s (0 leaks)"
		% [float(h1["damage"]), float(h2["damage"]), float(snap_d["peak_dps"]), str(ch3d_ok)]
	)


# ==============================================================================
# Milestone 13: Stage Editor + VoxExporter, ReleaseConfig Demo & tr() CSV,
# InputRebindManager & InputGlyphs
# ==============================================================================
func _test_milestone13_stage_editor_demo_rebind_localization() -> void:
	# 1) VoxExporter + StageEditorSession round-trip (4 brushes, x_mirror, undo/redo -> CustomStageLoader)
	var sess := StageEditorSessionScript.new(true)
	var init_cnt: int = int(sess.get_stats()["voxel_count"])
	sess.set_x_mirror(true)
	sess.set_material_palette_index(22) # Stone
	sess.set_brush(StageEditorSessionScript.Brush.SINGLE)
	sess.paint_at(Vector3i(6, 4, 10))
	var mirror_ok: bool = sess.get_voxel(Vector3i(6, 4, 10)) == 22 and sess.get_voxel(sess.get_mirror_cell(Vector3i(6, 4, 10))) == 22
	sess.set_brush(StageEditorSessionScript.Brush.CUBE_3X3)
	sess.paint_at(Vector3i(10, 6, 12))
	var after_cube: int = int(sess.get_stats()["voxel_count"])
	sess.set_brush(StageEditorSessionScript.Brush.BOX_FILL)
	sess.paint_at(Vector3i(12, 2, 14))
	sess.paint_at(Vector3i(14, 4, 16))
	var after_box: int = int(sess.get_stats()["voxel_count"])
	sess.set_brush(StageEditorSessionScript.Brush.ERASE)
	sess.paint_at(Vector3i(6, 4, 10))
	var erased_ok: bool = sess.get_voxel(Vector3i(6, 4, 10)) == 0
	var undo_ok: bool = sess.undo() and sess.get_voxel(Vector3i(6, 4, 10)) == 22
	var redo_ok: bool = sess.redo() and sess.get_voxel(Vector3i(6, 4, 10)) == 0
	var vox_bytes: PackedByteArray = sess.export_vox_bytes()
	var val_res: Dictionary = CustomStageLoaderScript.validate_vox_bytes(vox_bytes)
	var pal_ok: bool = VoxExporterScript.build_palette_colors().size() == 256
	_assert(
		init_cnt > 0 and mirror_ok and after_cube > init_cnt and after_box > after_cube
		and erased_ok and undo_ok and redo_ok and pal_ok
		and bool(val_res.get("ok", false)) and int(sess.get_stats()["core_count"]) >= 1,
		"M13 StageEditorSession & VoxExporter: 4 brushes, x_mirror, undo/redo & MagicaVoxel v150 round-trip (%d B, ok=%s)"
		% [vox_bytes.size(), str(val_res.get("ok", false))]
	)

	# 2) ReleaseConfig Demo Cap & Runtime CSV Localization (en / es / de / ja)
	var default_retail: bool = (not ReleaseConfigScript.IS_DEMO_BUILD) and (not ReleaseConfigScript.is_demo_build())
	ReleaseConfigScript.set_demo_override_for_test(1)
	var demo_cap_ok: bool = (
		ReleaseConfigScript.is_demo_build()
		and not ReleaseConfigScript.is_stage_demo_capped(10)
		and ReleaseConfigScript.is_stage_demo_capped(11)
		and not ReleaseConfigScript.get_demo_cta_text().is_empty()
	)
	ReleaseConfigScript.set_demo_override_for_test(-1)
	var restored_retail: bool = not ReleaseConfigScript.is_demo_build()

	var loaded_locales: int = ReleaseConfigScript.load_translations_from_csv("res://translations/en.csv", true)
	var prev_loc: String = TranslationServer.get_locale()
	var loc_map: Dictionary = {}
	for loc: String in ["en", "es", "de", "ja"]:
		TranslationServer.set_locale(loc)
		loc_map[loc] = tr("UI_SETTINGS")
	TranslationServer.set_locale("en")
	var tr_ok: bool = (
		loaded_locales == 4
		and str(loc_map.get("en", "")) == "SETTINGS"
		and str(loc_map.get("es", "")) != "UI_SETTINGS" and str(loc_map.get("es", "")) != "SETTINGS"
		and str(loc_map.get("de", "")) != "UI_SETTINGS" and str(loc_map.get("de", "")) != "SETTINGS"
		and str(loc_map.get("ja", "")) != "UI_SETTINGS" and str(loc_map.get("ja", "")) != "SETTINGS"
	)
	if not prev_loc.is_empty():
		TranslationServer.set_locale(prev_loc)
	_assert(
		default_retail and demo_cap_ok and restored_retail and tr_ok,
		"M13 ReleaseConfig Demo & Runtime tr() CSV: retailDefault=%s demoCap10/11=%s 4Locales=(%s/%s/%s/%s)"
		% [str(default_retail), str(demo_cap_ok), str(loc_map.get("en", "")), str(loc_map.get("es", "")), str(loc_map.get("de", "")), str(loc_map.get("ja", ""))]
	)

	# 3) InputRebindManager (conflict swap, serialize/deserialize, reset) & InputGlyphs (4 device families)
	var rm := InputRebindManagerScript.new()
	var orig_jump_k: int = rm.get_action_key_code("jump")
	var orig_dash_k: int = rm.get_action_key_code("dash")
	var orig_jump_j: int = rm.get_action_joy_button("jump")
	var orig_echo_j: int = rm.get_action_joy_button("deploy_echo_clone")
	# Swap jump <-> dash on keyboard and jump <-> deploy_echo_clone on joypad (automatic conflict swap)
	var rk_ok: bool = rm.rebind_key("jump", orig_dash_k) and rm.get_action_key_code("jump") == orig_dash_k and rm.get_action_key_code("dash") == orig_jump_k
	var rj_ok: bool = (
		orig_jump_j >= 0 and orig_echo_j >= 0 and orig_jump_j != orig_echo_j
		and rm.rebind_joypad("jump", orig_echo_j)
		and rm.get_action_joy_button("jump") == orig_echo_j
		and rm.get_action_joy_button("deploy_echo_clone") == orig_jump_j
	)
	var ser: Dictionary = rm.serialize()
	rm.reset_all()
	var reset_ok: bool = rm.get_action_key_code("jump") == orig_jump_k and rm.get_action_joy_button("jump") == orig_jump_j
	rm.deserialize(ser)
	var deser_ok: bool = rm.get_action_key_code("jump") == orig_dash_k and rm.get_action_joy_button("jump") == orig_echo_j
	rm.reset_all()

	var glyphs_ok: bool = (
		InputGlyphsScript.get_prompt("jump", InputGlyphsScript.Device.KBM) == "Space"
		and InputGlyphsScript.get_prompt("jump", InputGlyphsScript.Device.XBOX) == "A"
		and InputGlyphsScript.get_prompt("jump", InputGlyphsScript.Device.PLAYSTATION) == "Cross"
		and InputGlyphsScript.get_prompt("swing", InputGlyphsScript.Device.STEAM_DECK) == "R2"
		and InputGlyphsScript.get_deck_cycle_hints(InputGlyphsScript.Device.PLAYSTATION)[0] == "(L1)"
		and InputGlyphsScript.get_deck_cycle_hints(InputGlyphsScript.Device.XBOX)[0] == "[LB]"
	)
	_assert(
		rk_ok and rj_ok and reset_ok and deser_ok and glyphs_ok,
		"M13 InputRebindManager & InputGlyphs: keySwap=%s joySwap=%s ser/deser=%s reset=%s 4-family glyphs=%s"
		% [str(rk_ok), str(rj_ok), str(deser_ok), str(reset_ok), str(glyphs_ok)]
	)


# ==============================================================================
# Milestone 14: The Demolition Overhaul (4-Stage Structural Shear & Roof Cave-In,
# Core Cluster Destruction Accuracy, Persistent Rubble & Biome Atmosphere)
# ==============================================================================
func _test_milestone14_demolition_overhaul() -> void:
	# 1) Zero false self-collapses across untouched Stages 0..6
	var untouched_ok: bool = true
	var g_u := VoxelGrid.new()
	for pair: Array in [[0, 0], [1, 0], [2, 1], [3, 1], [4, 2], [5, 2], [6, 3]]:
		g_u.set_plot_tier(int(pair[1]))
		StageBuilder.build_incremental_stage(int(pair[0]), int(pair[1]), 1, g_u)
		var c_evs: Array[Dictionary] = g_u.step_structural_collapse(0.5)
		if not c_evs.is_empty():
			untouched_ok = false
	_assert(untouched_ok, "M14 Untouched Stages 0..6: 0 false self-collapses verified")

	# 2) 4-Stage Foundation Demolition Stress Gate (Timber Mill, Frostspire, Clockwork, Colossal >= 100 vox collapse each)
	var stress_cases: Array[Array] = [
		[0, 0, "TimberMill"],
		[4, 2, "Frostspire"],
		[5, 2, "Clockwork"],
		[6, 3, "Colossal"],
	]
	var stress_ok: bool = true
	var stress_summary: PackedStringArray = []
	for sc: Array in stress_cases:
		var s_idx: int = int(sc[0])
		var t_idx: int = int(sc[1])
		var label: String = str(sc[2])
		var gs := VoxelGrid.new()
		gs.set_plot_tier(t_idx)
		StageBuilder.build_incremental_stage(s_idx, t_idx, 1, gs)
		# Locate tall non-terrain building foundation columns (>= 8 overhead voxels) across 6 horizontal bands
		var blast_targets: Array[Vector3] = []
		var bands: int = 6
		for bi: int in range(bands):
			var tx: int = clampi(int(roundf(float(gs.width) * (0.20 + 0.12 * float(bi)))), 4, gs.width - 5)
			var found_t: bool = false
			for cz: int in range(gs.depth - 14, 8, -1):
				var overhead: int = 0
				for py: int in range(6, mini(gs.height - 1, 36)):
					if gs.is_solid(tx, py, cz):
						var pci: int = gs.idx(tx, py, cz)
						if (gs.flags[pci] & VoxelGrid.FLAG_TERRAIN) == 0:
							overhead += 1
				if overhead < 8:
					continue
				for cy: int in range(4, 11):
					if gs.is_solid(tx, cy, cz):
						var ci: int = gs.idx(tx, cy, cz)
						if (gs.flags[ci] & VoxelGrid.FLAG_TERRAIN) == 0 and VoxelGrid._is_kind_destructible(VoxelPalettes.get_kind(gs.materials[ci])):
							blast_targets.append(gs.cell_to_world_center(Vector3i(tx, cy, cz)))
							found_t = true
							break
				if found_t:
					break
		var collapsed_total: int = 0
		var max_island: int = 0
		for k: int in range(blast_targets.size()):
			gs.carve_crater(blast_targets[k], 5.4, 26.0, VoxelTypes.Element.FIRE, 1400 + s_idx * 37 + k)
			gs.tick_explosions(0.25)
			var cevs: Array[Dictionary] = gs.step_structural_collapse(0.25)
			for ev: Dictionary in cevs:
				var cnt: int = int(ev.get("count", 0))
				collapsed_total += cnt
				max_island = maxi(max_island, cnt)
		if collapsed_total < 100:
			stress_ok = false
		stress_summary.append("%s=%dvox(max=%d)" % [label, collapsed_total, max_island])
	_assert(
		stress_ok,
		"M14 4-Stage Demolition Collapse Stress Gate (>=100 vox each): %s" % ", ".join(stress_summary)
	)

	# 3) "CORE SHATTERED! 6 LEFT" Root Fix: partial 2x2x2 Core crater clip emits 0 core_breaks & keeps remaining_cores;
	# full crater shatter emits strictly 1 core_cluster_destroyed=true; direct damage_cell shatters cluster & decrements
	var gc := VoxelGrid.new()
	gc.set_plot_tier(0)
	gc.clear()
	gc.fill_box(0, 0, 0, gc.width - 1, 0, gc.depth - 1, VoxelPalettes.MAT_BEDROCK)
	# Place 2 separate 2x2x2 Core clusters (remaining_cores == 2)
	gc.fill_box(16, 4, 24, 17, 5, 25, VoxelPalettes.MAT_CORE_MAGENTA)
	gc.fill_box(40, 4, 24, 41, 5, 25, VoxelPalettes.MAT_CORE_CYAN)
	gc._rebuild_core_clusters()
	var cores_init: int = gc.remaining_cores
	# Partial crater clip on corner (16,4,24) -> clips >=1 voxel while leaving (17,5,25) intact -> 0 core_breaks!
	var partial_cr: Dictionary = gc.carve_crater(gc.cell_to_world_center(Vector3i(15, 3, 23)), 1.75, 50.0, VoxelTypes.Element.NONE, 1413)
	var partial_cb: Array = partial_cr.get("core_breaks", []) as Array
	var partial_ok: bool = (
		int(partial_cr.get("destroyed_count", 0)) >= 1
		and partial_cb.is_empty()
		and gc.remaining_cores == 2
		and gc.get_mat(17, 5, 25) == VoxelPalettes.MAT_CORE_MAGENTA
	)
	# Full crater shatter on cluster #1 -> strictly 1 core_cluster_destroyed=true, remaining_cores == 1
	var full_cr: Dictionary = gc.carve_crater(gc.cell_to_world_center(Vector3i(17, 5, 25)), 3.2, 50.0, VoxelTypes.Element.NONE, 1414)
	var full_cb: Array = full_cr.get("core_breaks", []) as Array
	var full_crater_ok: bool = (
		full_cb.size() == 1
		and bool((full_cb[0] as Dictionary).get("core_cluster_destroyed", false))
		and int((full_cb[0] as Dictionary).get("remaining_cores", -1)) == 1
		and gc.remaining_cores == 1
	)
	# Direct damage_cell on cluster #2 -> shatters entire cluster cleanly, remaining_cores == 0
	var dr_c2: Dictionary = gc.damage_cell(Vector3i(40, 4, 24), 999, true)
	var direct_ok: bool = bool(dr_c2.get("core_cluster_destroyed", false)) and int(dr_c2.get("remaining_cores", -1)) == 0 and gc.remaining_cores == 0
	_assert(
		cores_init == 2 and partial_ok and full_crater_ok and direct_ok,
		"M14 Core Cluster Destruction Root Fix: init=%d partialClip=(destroyed=%d,cb=%d,rem=2:%s) fullCrater=%s direct=%s"
		% [cores_init, int(partial_cr.get("destroyed_count", 0)), partial_cb.size(), str(partial_ok), str(full_crater_ok), str(direct_ok)]
	)

	# 4) Demolition Overhaul Budgets & Atmosphere Contrast (FallingBodyPool 10, Rubble 3072/10, Frostspire ambient <= 0.45)
	var atmo14: Node3D = BiomeAtmosphereScript.new()
	var env14 := Environment.new()
	var sky14 := ProceduralSkyMaterial.new()
	var k14 := DirectionalLight3D.new()
	var r14 := DirectionalLight3D.new()
	atmo14.setup(env14, sky14, k14, r14)
	var motion_ok: bool = true
	for bid: int in [
		VoxelTypes.BiomeId.GOLDEN_VIADUCT,
		VoxelTypes.BiomeId.INDUSTRIAL_DEPOT,
		VoxelTypes.BiomeId.NORDIC_FROSTSPIRE,
		VoxelTypes.BiomeId.CLOCKWORK_GORGE,
		VoxelTypes.BiomeId.SUNSET_FORTRESS,
	]:
		atmo14.apply_biome(bid)
		atmo14.tick(0.05)
		if atmo14.get_env_motion_count() <= 0:
			motion_ok = false
	atmo14.apply_biome(VoxelTypes.BiomeId.NORDIC_FROSTSPIRE)
	var frost_amb: float = env14.ambient_light_energy
	atmo14.free()
	k14.free()
	r14.free()
	_assert(
		FallingBodyPoolScript.MAX_BODIES == 10
		and VoxelRubbleSimScript.DEFAULT_MAX_RUBBLE == 3072
		and VoxelRubbleSimScript.MAX_PILE_PER_CELL == 10
		and frost_amb <= 0.45 and motion_ok,
		"M14 Overhaul Visual Constants: MAX_BODIES=%d RUBBLE=%d/pile=%d FrostspireAmb=%.2f EnvMotion5Biomes=%s"
		% [FallingBodyPoolScript.MAX_BODIES, VoxelRubbleSimScript.DEFAULT_MAX_RUBBLE, VoxelRubbleSimScript.MAX_PILE_PER_CELL, frost_amb, str(motion_ok)]
	)


# ==============================================================================
# Milestone 15: Load-Bearing Pillars, Detachable Bridges, Spinning Rotors,
# 22-Voxel Hinge Topple & Grounded Biome Fixtures
# ==============================================================================
func _test_milestone15_load_bearing_rotors_and_material_debris() -> void:
	# 1) Zero untouched collapses across Stages 0..6, Procedural Tiers 0..3 & all 5 Bosses + Frostspire/Colossal >= 150 vox
	var untouched_all_ok: bool = true
	var g_chk := VoxelGrid.new()
	for t_i: int in range(4):
		g_chk.set_plot_tier(t_i)
		ProceduralStageBuilderScript.build_procedural_stage(g_chk, 20261224 + t_i, t_i, 1)
		if not g_chk.step_structural_collapse(0.5).is_empty():
			untouched_all_ok = false
	for bid: String in ["iron_cathedral", "walking_foundry", "frozen_leviathan", "clockwork_colossus", "worldbreaker"]:
		g_chk.set_plot_tier(2)
		BossStageBuilderScript.build_boss_stage(g_chk, bid, 2, 2)
		if not g_chk.step_structural_collapse(0.5).is_empty():
			untouched_all_ok = false

	# Frostspire Citadel (Stage 4, Tier 2) & Colossal Megacomplex (Stage 6, Tier 3) load-bearing front blasts >= 150 vox each
	var frost_col: int = _run_m15_load_bearing_collapse_probe(4, 2)
	var coloss_col: int = _run_m15_load_bearing_collapse_probe(6, 3)
	_assert(
		VoxelTypes.FLAG_LOAD_BEARING == 16 and untouched_all_ok and frost_col >= 150 and coloss_col >= 150,
		"M15 Load-Bearing Pillars & Detachable Bridges: untouchedAll=%s Frostspire=%dvox Colossal=%dvox (>=150)"
		% [str(untouched_all_ok), frost_col, coloss_col]
	)

	# 2) Interactive Spinning Rotors (MAT_MACHINERY_ROTOR = 55): stage/proc/boss detection + live detach/slice/crash
	var dp_r := DemoPropsSystemScript.new()
	var stages_rotors_ok: bool = true
	for pair: Array in [[1, 0], [2, 1], [3, 1], [4, 2], [5, 2], [6, 3]]:
		g_chk.set_plot_tier(int(pair[1]))
		StageBuilder.build_incremental_stage(int(pair[0]), int(pair[1]), 1, g_chk)
		dp_r.scan_stage_props(g_chk, VoxelTypes.BiomeId.INDUSTRIAL_DEPOT)
		if dp_r.get_active_rotor_count() < 2:
			stages_rotors_ok = false
	var g_rp1 := VoxelGrid.new()
	var g_rp2 := VoxelGrid.new()
	g_rp1.set_plot_tier(1)
	g_rp2.set_plot_tier(1)
	ProceduralStageBuilderScript.build_procedural_stage(g_rp1, 20261224, 1, 2)
	ProceduralStageBuilderScript.build_procedural_stage(g_rp2, 20261224, 1, 2)
	dp_r.scan_stage_props(g_rp1, VoxelTypes.BiomeId.CLOCKWORK_GORGE)
	var proc_rotors_ok: bool = g_rp1.materials == g_rp2.materials and dp_r.get_active_rotor_count() >= 2
	var boss_rotors_ok: bool = true
	for bid: String in ["iron_cathedral", "walking_foundry", "frozen_leviathan", "clockwork_colossus", "worldbreaker"]:
		g_chk.set_plot_tier(2)
		BossStageBuilderScript.build_boss_stage(g_chk, bid, 2, 2)
		dp_r.scan_stage_props(g_chk, VoxelTypes.BiomeId.INDUSTRIAL_DEPOT)
		if dp_r.get_active_rotor_count() < 2:
			boss_rotors_ok = false

	# Live rotor detach -> gyroscopic slices -> crash
	var sim_rt := GameSim.new()
	sim_rt.load_incremental_stage(0, 0, 1, false)
	sim_rt.grid.clear()
	sim_rt.grid.fill_box(0, 0, 0, sim_rt.grid.width - 1, 0, sim_rt.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_rt.grid.set_voxel(4, 1, 8, VoxelPalettes.MAT_CORE_MAGENTA)
	sim_rt.grid.fill_box(22, 1, 20, 44, 14, 38, VoxelPalettes.MAT_BRICK_RED)
	sim_rt.grid.fill_box(20, 6, 30, 21, 7, 31, VoxelPalettes.MAT_MACHINERY_ROTOR)
	sim_rt.demo_props.scan_stage_props(sim_rt.grid, VoxelTypes.BiomeId.CLOCKWORK_GORGE)
	var rem_rt0: int = sim_rt.grid.remaining_destructible
	var det_evs: Array[Dictionary] = []
	var detached_ok: bool = sim_rt.demo_props.detach_rotor(0, sim_rt, det_evs)
	var saw_detach: bool = detached_ok and not det_evs.is_empty() and str(det_evs[0].get("type", "")) == "rotor_detach"
	sim_rt.phase = VoxelTypes.GamePhase.PLAYING
	var slice_cnt: int = 0
	var saw_crash: bool = false
	for _t: int in range(180): # 1.5s > 1.3s rotor flight
		for ev: Dictionary in sim_rt.step(DT):
			var et: String = str(ev.get("type", ""))
			if et == "rotor_slice":
				slice_cnt += 1
			elif et == "rotor_crash":
				saw_crash = true
	var rt_carved: int = rem_rt0 - sim_rt.grid.remaining_destructible
	_assert(
		VoxelPalettes.MAT_MACHINERY_ROTOR == 55
		and stages_rotors_ok and proc_rotors_ok and boss_rotors_ok
		and saw_detach and slice_cnt >= 2 and saw_crash and rt_carved >= 40,
		"M15 Spinning Rotors: stages=%s proc=%s bosses=%s detach=%s slices=%d crash=%s carved=%dvox"
		% [str(stages_rotors_ok), str(proc_rotors_ok), str(boss_rotors_ok), str(saw_detach), slice_cnt, str(saw_crash), rt_carved]
	)

	# 3) 22-Voxel Hinge Topple (24-vox island topples!), Grounded Biome Fixtures (ENV_MOTION_CAP==160) & DemoPropsView Rotors
	var pool22: Node3D = FallingBodyPoolScript.new()
	var g22 := VoxelGrid.new()
	g22.set_plot_tier(0)
	g22.clear()
	g22.fill_box(0, 0, 0, g22.width - 1, 0, g22.depth - 1, VoxelPalettes.MAT_BEDROCK)
	var base22: Vector3 = g22.cell_to_world_center(Vector3i(30, 6, 30))
	var pts22 := PackedVector3Array()
	var cols22 := PackedColorArray()
	for k: int in range(24):
		pts22.append(base22 + Vector3(0.0, float(k % 4) * 0.3, 0.0))
		cols22.append(Color.TAN)
	pool22.spawn_from_collapse_event({
		"pos": base22, "count": 24, "dominant_mat": VoxelTypes.AudioMaterial.WOOD, "spread_x": 1.2,
		"positions": pts22, "colors": cols22, "mesh_arrays": [], "core_cells": PackedInt32Array(),
	}, base22 + Vector3(0.0, 0.0, 2.0))
	var saw_24_creak: bool = false
	var saw_24_dust: bool = false
	for _t: int in range(90):
		for ev: Dictionary in pool22.step(g22, DT):
			var et: String = str(ev.get("type", ""))
			if et == "collapse_creak":
				saw_24_creak = true
			elif et == "collapse_topple_dust":
				saw_24_dust = true
	pool22.free()

	var dpv15: Node3D = DemoPropsViewScript.new()
	dpv15.sync_from_snapshot({
		"rockets": [], "cranes": [], "surges": [],
		"rotors": [
			{"id": 0, "active": true, "detached": false, "pos": Vector3(-4.0, 6.0, -16.0), "vel": Vector3.ZERO, "dir": Vector3.RIGHT, "spin_angle": 0.4, "is_brass": false, "radius": 1.15, "ttl": 1.3, "max_ttl": 1.3},
			{"id": 1, "active": true, "detached": true, "pos": Vector3(2.0, 6.0, -16.0), "vel": Vector3(12.0, 0.0, -4.0), "dir": Vector3.RIGHT, "spin_angle": 2.4, "is_brass": true, "radius": 1.15, "ttl": 0.8, "max_ttl": 1.3},
		],
	}, 0.016)
	var dpv15_ok: bool = dpv15.get_active_rotor_count() == 2 and dpv15.get_detached_rotor_count() == 1
	dpv15.clear()
	dpv15_ok = dpv15_ok and dpv15.get_active_rotor_count() == 0
	dpv15.free()
	_assert(
		FallingBodyPoolScript.TOPPLE_MIN_VOXELS == 22 and saw_24_creak and saw_24_dust
		and BiomeAtmosphereScript.ENV_MOTION_CAP == 160 and dpv15_ok,
		"M15 22-Vox Topple & Rotor View: TOPPLE_MIN=%d 24voxCreak/Dust=%s/%s ENV_CAP=%d RotorView=%s (0 leaks)"
		% [FallingBodyPoolScript.TOPPLE_MIN_VOXELS, str(saw_24_creak), str(saw_24_dust), BiomeAtmosphereScript.ENV_MOTION_CAP, str(dpv15_ok)]
	)


func _run_m15_load_bearing_collapse_probe(s_idx: int, t_idx: int) -> int:
	var gs := VoxelGrid.new()
	gs.set_plot_tier(t_idx)
	StageBuilder.build_incremental_stage(s_idx, t_idx, 1, gs)
	var targets: Array[Vector3] = []
	for bi: int in range(6):
		var tx: int = clampi(int(roundf(float(gs.width) * (0.18 + 0.13 * float(bi)))), 4, gs.width - 5)
		var found: bool = false
		for cz: int in range(gs.depth - 14, 8, -1):
			for cy: int in range(4, 12):
				if gs.is_solid(tx, cy, cz):
					var ci: int = gs.idx(tx, cy, cz)
					if (gs.flags[ci] & VoxelTypes.FLAG_LOAD_BEARING) != 0:
						targets.append(gs.cell_to_world_center(Vector3i(tx, cy, cz)))
						found = true
						break
			if found:
				break
	var total_col: int = 0
	for k: int in range(targets.size()):
		gs.carve_crater(targets[k], 5.4, 28.0, VoxelTypes.Element.FIRE, 1500 + s_idx * 41 + k)
		gs.tick_explosions(0.25)
		for ev: Dictionary in gs.step_structural_collapse(0.25):
			total_col += int(ev.get("count", 0))
	return total_col


# ==============================================================================
# Milestone 16: Demolition Finisher, Stage 0 3-Zone Core Pacing,
# Diminishing Collapse Scrap & Immediate Post-Ascension Power
# ==============================================================================
func _test_milestone16_finisher_stage0_pacing_and_ascension_power() -> void:
	# 1) DemolitionFinisherSystem: tiny-grid skip, >=80% arm + 1-hit total collapse & +35% bonus,
	#    1-core + >=60% arm, Boss >1-component 85% guard & stage-load reset
	var sim_f := GameSim.new()
	sim_f.load_incremental_stage(0, 0, 1, false)
	sim_f.grid.clear()
	sim_f.grid.fill_box(0, 0, 0, sim_f.grid.width - 1, 0, sim_f.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_f.grid.fill_box(28, 1, 28, 31, 3, 31, VoxelPalettes.MAT_BRICK_RED) # 48 vox (< 100 tiny-grid guard)
	sim_f.grid.set_voxel(30, 4, 30, VoxelPalettes.MAT_CORE_MAGENTA)
	sim_f.grid.building_voxels_initial = 49
	sim_f.grid.building_voxels_remaining = 4
	sim_f.finisher.reset()
	var tiny_evs: Array[Dictionary] = []
	var tiny_skip_ok: bool = not sim_f.finisher.evaluate_arming(sim_f.grid, VoxelTypes.GamePhase.PLAYING, tiny_evs)

	# 80% arming + 1-hit execution on real Stage 0
	sim_f.load_incremental_stage(0, 0, 1, false)
	sim_f.phase = VoxelTypes.GamePhase.PLAYING
	var init_b: int = sim_f.grid.building_voxels_initial
	sim_f.grid.building_voxels_remaining = int(floor(float(init_b) * 0.18)) # 82% destroyed
	var arm_evs: Array[Dictionary] = []
	var armed_80: bool = sim_f.finisher.evaluate_arming(sim_f.grid, VoxelTypes.GamePhase.PLAYING, arm_evs)
	var saw_armed_ev: bool = not arm_evs.is_empty() and str(arm_evs[0].get("type", "")) == "finisher_armed"
	var fin_before_scrap: float = float(sim_f.economy.ledger.get_account("scrap").source_breakdown.get("finisher", 0.0))
	var exec_evs: Array[Dictionary] = []
	var exec_ok: bool = sim_f.finisher.try_execute_on_hit(sim_f, sim_f.finisher.target_pos, exec_evs)
	var saw_trig_ev: bool = false
	var saw_fin_clear: bool = false
	for ev: Dictionary in exec_evs:
		var et: String = str(ev.get("type", ""))
		if et == "demolition_finisher_triggered" and int(ev.get("collapsed_voxels", 0)) > 0:
			saw_trig_ev = true
		elif et == "stage_clear":
			saw_fin_clear = true
	var fin_scrap_gain: float = float(sim_f.economy.ledger.get_account("scrap").source_breakdown.get("finisher", 0.0)) - fin_before_scrap

	# 1-core + >=60% arming + Boss >1-component 85% guard + reset on stage load
	sim_f.load_incremental_stage(0, 0, 1, false)
	var reset_ok: bool = (not sim_f.finisher.armed) and (not sim_f.finisher.triggered)
	sim_f.grid.remaining_cores = 1
	sim_f.grid.building_voxels_remaining = int(floor(float(sim_f.grid.building_voxels_initial) * 0.35)) # 65% destroyed
	var arm_60_evs: Array[Dictionary] = []
	var armed_60_1core: bool = sim_f.finisher.evaluate_arming(sim_f.grid, VoxelTypes.GamePhase.PLAYING, arm_60_evs)

	# Boss guard (Stage 10 = Boss 0 with 4 intact components): blocked at 82%, arms at 87%
	sim_f.load_incremental_stage(9, 2, 2, false)
	sim_f.grid.building_voxels_remaining = int(floor(float(sim_f.grid.building_voxels_initial) * 0.18)) # 82%
	var boss_evs1: Array[Dictionary] = []
	var boss_blocked_82: bool = not sim_f.finisher.evaluate_arming(sim_f.grid, VoxelTypes.GamePhase.PLAYING, boss_evs1, sim_f.boss)
	sim_f.grid.building_voxels_remaining = int(floor(float(sim_f.grid.building_voxels_initial) * 0.13)) # 87%
	var boss_evs2: Array[Dictionary] = []
	var boss_arms_87: bool = sim_f.finisher.evaluate_arming(sim_f.grid, VoxelTypes.GamePhase.PLAYING, boss_evs2, sim_f.boss)
	_assert(
		tiny_skip_ok and armed_80 and saw_armed_ev and exec_ok and saw_trig_ev and saw_fin_clear and fin_scrap_gain > 0.0
		and reset_ok and armed_60_1core and boss_blocked_82 and boss_arms_87,
		"M16 DemolitionFinisherSystem: tinySkip=%s arm80=%s exec=%s (+%.1f finSCR) arm60/1core=%s bossGuard82/87=%s/%s reset=%s"
		% [str(tiny_skip_ok), str(armed_80), str(exec_ok and saw_trig_ev and saw_fin_clear), fin_scrap_gain, str(armed_60_1core), str(boss_blocked_82), str(boss_arms_87), str(reset_ok)]
	)

	# 2) Stage 0 (Timber Mill) 3-Zone Core Architecture (2/2/2, 0 untouched collapses, >=1000 front collapse w/ Zone 2&3 cores surviving)
	var g0 := VoxelGrid.new()
	g0.set_plot_tier(0)
	StageBuilder.build_incremental_stage(0, 0, 1, g0)
	var z1_c: int = 0
	var z2_c: int = 0
	var z3_c: int = 0
	var all_y_ok: bool = true
	for wpos: Vector3 in g0.get_core_world_positions():
		var cc: Vector3i = g0.world_to_cell(wpos)
		if cc.y < 6:
			all_y_ok = false
		if cc.z >= 36:
			z1_c += 1
		elif cc.z >= 18:
			z2_c += 1
		else:
			z3_c += 1
	var untouched_s0: bool = g0.step_structural_collapse(0.5).is_empty()
	# Blast front viaduct piers (z~41, y=5) -> big collapse while mid & rear cores survive
	var front_col: int = 0
	for fx: int in [12, 20, 41, 49]:
		g0.carve_crater(g0.cell_to_world_center(Vector3i(fx, 5, 41)), 5.0, 26.0, VoxelTypes.Element.FIRE, 1600 + fx)
		g0.tick_explosions(0.25)
		for ev: Dictionary in g0.step_structural_collapse(0.25):
			front_col += int(ev.get("count", 0))
	var cores_surviving: int = g0.remaining_cores
	_assert(
		z1_c == 2 and z2_c == 2 and z3_c == 2 and all_y_ok and untouched_s0 and front_col >= 1000 and cores_surviving >= 4,
		"M16 Stage 0 3-Zone Pacing: cores=%d/%d/%d y>=6=%s untouched=%s frontCollapse=%dvox coresSurviving=%d"
		% [z1_c, z2_c, z3_c, str(all_y_ok), str(untouched_s0), front_col, cores_surviving]
	)

	# 3) Diminishing Collapse Scrap & Immediate Post-Ascension Power
	var eff_40: float = BalanceConfigScript.effective_collapse_scrap_voxels(40)
	var eff_400: float = BalanceConfigScript.effective_collapse_scrap_voxels(400)
	var eff_1400: float = BalanceConfigScript.effective_collapse_scrap_voxels(1400)
	var dim_ok: bool = is_equal_approx(eff_40, 40.0) and eff_400 > 100.0 and eff_400 < 160.0 and eff_1400 > 180.0 and eff_1400 < 250.0
	var econ_m16 := EconomyStateScript.new()
	econ_m16.highest_stage_cleared = 5
	econ_m16.lifetime_scrap = 1.5e8
	econ_m16.run_scrap = 1.5e8
	var asc1_m16: Dictionary = econ_m16.perform_ascension()
	var blitz_stg1: float = econ_m16.get_veteran_blitz_mult(1)
	var blitz_stg8: float = econ_m16.get_veteran_blitz_mult(8)
	_assert(
		dim_ok and bool(asc1_m16.get("ok", false))
		and econ_m16.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER) >= 1
		and econ_m16.scrap >= 200.0
		and absf(blitz_stg1 - 1.35) < 0.01 and is_equal_approx(blitz_stg8, 1.0)
		and econ_m16.get_equipped_item("bat") == "eq_bat_rebar_club",
		"M16 Diminishing Collapse & Post-Asc Power: eff(40/400/1400)=(%.0f/%.1f/%.1f) crew=%d stipend=%.0f blitz=%.2fx/%.2fx bat=%s"
		% [eff_40, eff_400, eff_1400, econ_m16.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER), econ_m16.scrap, blitz_stg1, blitz_stg8, econ_m16.get_equipped_item("bat")]
	)


# ==============================================================================
# Milestone 17: Combo Momentum Escalation, Golden Opportunities & Stage Telemetry
# ==============================================================================
func _test_milestone17_spectacle_momentum_opportunities_and_telemetry() -> void:
	# 1) ComboMomentumSystem: all 5 tiers (10x/25x/50x/100x/250x) + combo break & stage reload reset
	var sim_cm := GameSim.new()
	sim_cm.load_incremental_stage(0, 0, 1, false)
	sim_cm.phase = VoxelTypes.GamePhase.PLAYING
	var hit_p := Vector3(0.0, 6.0, -18.0)
	var cm_evs: Array[Dictionary] = []

	var t1: int = sim_cm.combo_momentum.evaluate_combo(sim_cm, 5, hit_p, cm_evs)
	var t1_ok: bool = (
		t1 == 1
		and sim_cm.combo_momentum.get_label() == "5x +10% SCR"
		and is_equal_approx(sim_cm.combo_momentum.get_scrap_mult(), 1.10)
		and is_equal_approx(sim_cm.combo_momentum.get_ball_speed_mult(), 1.0)
		and is_equal_approx(sim_cm.combo_momentum.get_explosive_crater_bonus(), 0.0)
	)
	var t2: int = sim_cm.combo_momentum.evaluate_combo(sim_cm, 25, hit_p, cm_evs)
	var t2_ok: bool = (t2 == 2 and is_equal_approx(sim_cm.combo_momentum.get_ball_speed_mult(), 1.25))

	var t3: int = sim_cm.combo_momentum.evaluate_combo(sim_cm, 50, hit_p, cm_evs)
	var t3_ok: bool = (t3 == 3 and is_equal_approx(sim_cm.combo_momentum.get_explosive_crater_bonus(), 1.6))

	var balls_before_frenzy: int = sim_cm._count_active_balls()
	var t4: int = sim_cm.combo_momentum.evaluate_combo(sim_cm, 100, hit_p, cm_evs)
	var balls_after_frenzy: int = sim_cm._count_active_balls()
	var snap_t4: Dictionary = sim_cm.combo_momentum.get_snapshot()
	var t4_ok: bool = (
		t4 == 4
		and is_equal_approx(float(snap_t4.get("multiball_timer", 0.0)), 12.0)
		and int(snap_t4.get("bonus_balls", 0)) == 6
		and balls_after_frenzy >= balls_before_frenzy + 6
		and balls_after_frenzy <= 50
	)

	var t5: int = sim_cm.combo_momentum.evaluate_combo(sim_cm, 250, hit_p, cm_evs)
	var tier_ev_cnt: int = 0
	var saw_cataclysm: bool = false
	var cata_vox: int = 0
	var cata_scrap: float = 0.0
	for ev: Dictionary in cm_evs:
		var et: String = str(ev.get("type", ""))
		if et == "combo_tier_reached":
			tier_ev_cnt += 1
		elif et == "stadium_demolition_event":
			saw_cataclysm = true
			cata_vox = int(ev.get("destroyed_count", 0))
			cata_scrap = float(ev.get("bonus_scrap", 0.0))
	var t5_ok: bool = (t5 == 5 and tier_ev_cnt == 5 and saw_cataclysm and cata_vox > 0 and cata_scrap > 0.0)

	# Break combo -> tier resets cleanly to 0; stage reload clears frenzy timer & bonus balls
	sim_cm.combo_momentum.evaluate_combo(sim_cm, 0, hit_p, cm_evs)
	var break_ok: bool = (
		sim_cm.combo_momentum.tier == 0
		and is_equal_approx(sim_cm.combo_momentum.get_scrap_mult(), 1.0)
		and is_equal_approx(sim_cm.combo_momentum.get_ball_speed_mult(), 1.0)
		and is_equal_approx(sim_cm.combo_momentum.get_explosive_crater_bonus(), 0.0)
	)
	sim_cm.load_incremental_stage(0, 0, 1, false)
	var reload_ok: bool = (
		sim_cm.combo_momentum.tier == 0
		and is_equal_approx(sim_cm.combo_momentum.multiball_timer, 0.0)
		and sim_cm.combo_momentum.bonus_balls_active == 0
	)
	_assert(
		t1_ok and t2_ok and t3_ok and t4_ok and t5_ok and break_ok and reload_ok,
		"M17 ComboMomentumSystem: 5 tiers=%s/%s/%s/%s/%s (balls=%d->%d cata=%dvox/+%.0fSCR) break=%s reload=%s"
		% [str(t1_ok), str(t2_ok), str(t3_ok), str(t4_ok), str(t5_ok), balls_before_frenzy, balls_after_frenzy, cata_vox, cata_scrap, str(break_ok), str(reload_ok)]
	)

	# 2) GoldenOpportunitySystem: surface spawn, TTL expiry, Gold Rush 1.8x rate & all 4 claim kinds (0 new currencies)
	var sim_op := GameSim.new()
	sim_op.load_incremental_stage(0, 0, 1, false)
	sim_op.phase = VoxelTypes.GamePhase.PLAYING
	sim_op.economy.ledger.grant_raw("relics", 1.0, "test")
	var op_evs: Array[Dictionary] = []

	# Gold Rush spawn acceleration (1.8x)
	sim_op.active_modifier_id = ""
	sim_op.opportunities.spawn_timer = 30.0
	sim_op.opportunities.step(sim_op, 5.0, op_evs)
	var norm_delta: float = 30.0 - sim_op.opportunities.spawn_timer
	sim_op.active_modifier_id = "gold_rush"
	sim_op.opportunities.spawn_timer = 30.0
	sim_op.opportunities.step(sim_op, 5.0, op_evs)
	var rush_delta: float = 30.0 - sim_op.opportunities.spawn_timer
	var rush_rate_ok: bool = absf((rush_delta / maxf(0.01, norm_delta)) - 1.8) < 0.02
	sim_op.active_modifier_id = ""

	# Surface spawn (y >= 4), miss outside 3.2u, expire at TTL
	op_evs.clear()
	var spawned_ok: bool = sim_op.opportunities.spawn_opportunity(sim_op, GoldenOpportunitySystemScript.OpportunityKind.GOLDEN_CORE, op_evs)
	var spawn_y_ok: bool = sim_op.opportunities.cell.y >= 4 and sim_op.opportunities.active
	var saw_spawn_ev: bool = (not op_evs.is_empty() and str(op_evs[0].get("type", "")) == "golden_opportunity_spawned")
	var far_miss: bool = not sim_op.opportunities.try_claim_at(sim_op, sim_op.opportunities.pos + Vector3(6.0, 0.0, 0.0), op_evs)
	sim_op.opportunities.step(sim_op, 19.0, op_evs)
	var ttl_expired_ok: bool = not sim_op.opportunities.active

	# Claim 1: GOLDEN_CORE (finite capped Scrap)
	op_evs.clear()
	sim_op.opportunities.spawn_opportunity(sim_op, GoldenOpportunitySystemScript.OpportunityKind.GOLDEN_CORE, op_evs)
	var gc_claimed: bool = sim_op.opportunities.try_claim_at(sim_op, sim_op.opportunities.pos, op_evs)
	var gc_scrap: float = 0.0
	for ev: Dictionary in op_evs:
		if str(ev.get("type", "")) == "golden_opportunity_claimed":
			gc_scrap = float(ev.get("scrap_bonus", 0.0))
	var gc_ok: bool = gc_claimed and gc_scrap > 0.0 and is_finite(gc_scrap) and gc_scrap <= GoldenOpportunitySystemScript.MAX_FINITE_SCRAP_PAYOUT

	# Claim 2: UNSTABLE_REACTOR (3 staggered chain blasts)
	op_evs.clear()
	sim_op.opportunities.spawn_opportunity(sim_op, GoldenOpportunitySystemScript.OpportunityKind.UNSTABLE_REACTOR, op_evs)
	var ur_claimed: bool = sim_op.opportunities.try_claim_at(sim_op, sim_op.opportunities.pos, op_evs)
	for _s: int in range(10):
		sim_op.opportunities.step(sim_op, 0.05, op_evs)
	var reactor_blasts: int = 0
	var reactor_vox: int = 0
	for ev: Dictionary in op_evs:
		if str(ev.get("type", "")) == "explosion":
			reactor_blasts += 1
			reactor_vox += int(ev.get("destroyed_count", 0))
	var ur_ok: bool = ur_claimed and reactor_blasts >= 3 and reactor_vox > 0

	# Claim 3: SUPPLY_CACHE (12s Super-Charge + elem swings + 4 temp balls <= 50)
	op_evs.clear()
	var sc_balls0: int = sim_op._count_active_balls()
	sim_op.opportunities.spawn_opportunity(sim_op, GoldenOpportunitySystemScript.OpportunityKind.SUPPLY_CACHE, op_evs)
	var sc_claimed: bool = sim_op.opportunities.try_claim_at(sim_op, sim_op.opportunities.pos, op_evs)
	var sc_balls1: int = sim_op._count_active_balls()
	var sc_ok: bool = (
		sc_claimed
		and sim_op.opportunities.is_supply_cache_active()
		and sim_op.player.state.bat_element != VoxelTypes.Element.NONE
		and sim_op.player.state.bat_elem_swings >= 6
		and sc_balls1 >= sc_balls0 + 4
		and sc_balls1 <= 50
	)

	# Claim 4: TREASURE_VAULT (Core Shards + Relics when unlocked, strictly 5 currencies)
	op_evs.clear()
	sim_op.opportunities.spawn_opportunity(sim_op, GoldenOpportunitySystemScript.OpportunityKind.TREASURE_VAULT, op_evs)
	var tv_claimed: bool = sim_op.opportunities.try_claim_at(sim_op, sim_op.opportunities.pos, op_evs)
	var tv_shards: int = 0
	var tv_relics: int = 0
	for ev: Dictionary in op_evs:
		if str(ev.get("type", "")) == "golden_opportunity_claimed":
			tv_shards = int(ev.get("shards_bonus", 0))
			tv_relics = int(ev.get("relics_bonus", 0))
	var tv_ok: bool = tv_claimed and tv_shards >= 3 and tv_shards <= 8 and tv_relics >= 1 and tv_relics <= 2
	var five_curr_ok: bool = (CurrencyLedgerScript.IDS.size() == 5)
	_assert(
		rush_rate_ok and spawned_ok and spawn_y_ok and saw_spawn_ev and far_miss and ttl_expired_ok
		and gc_ok and ur_ok and sc_ok and tv_ok and five_curr_ok,
		"M17 GoldenOpportunitySystem: rush1.8x=%s spawn(y>=4)=%s ttl=%s kinds=(GC=%.0f UR=%dx/%dvox SC=%d->%d TV=+%dS/+%dR) curr=%d"
		% [str(rush_rate_ok), str(spawn_y_ok), str(ttl_expired_ok), gc_scrap, reactor_blasts, reactor_vox, sc_balls0, sc_balls1, tv_shards, tv_relics, CurrencyLedgerScript.IDS.size()]
	)

	# 3) Rich Stage Report Telemetry on stage_clear (max_ball_speed, best_impact_scrap, mvp_worker, has_replay_highlight)
	var sim_tel := GameSim.new()
	sim_tel.load_incremental_stage(0, 0, 1, false)
	sim_tel.phase = VoxelTypes.GamePhase.PLAYING
	sim_tel.stage_max_ball_speed = 46.5
	sim_tel.record_impact_scrap(1850.0, "Pro Slugger")
	sim_tel.record_impact_scrap(420.0, "Player")
	sim_tel.stage_max_collapse = 140
	for wpos: Vector3 in sim_tel.grid.get_core_world_positions():
		sim_tel.grid.damage_cell(sim_tel.grid.world_to_cell(wpos), 999, true)
	var clear_ev: Dictionary = {}
	for _t: int in range(4):
		for ev: Dictionary in sim_tel.step(DT):
			if str(ev.get("type", "")) == "stage_clear":
				clear_ev = ev
				break
		if not clear_ev.is_empty():
			break
	var tel_ok: bool = (
		not clear_ev.is_empty()
		and float(clear_ev.get("max_ball_speed", 0.0)) >= 46.5
		and float(clear_ev.get("best_impact_scrap", 0.0)) >= 1850.0
		and str(clear_ev.get("mvp_worker", "")) == "Pro Slugger"
		and bool(clear_ev.get("has_replay_highlight", false))
	)
	_assert(
		tel_ok,
		"M17 Stage Report Telemetry: spd=%.1f bestHit=%.0f mvp=%s replayHighlight=%s"
		% [float(clear_ev.get("max_ball_speed", 0.0)), float(clear_ev.get("best_impact_scrap", 0.0)), str(clear_ev.get("mvp_worker", "")), str(clear_ev.get("has_replay_highlight", false))]
	)


# ==============================================================================
# Milestone 18: Adaptive Demolition Assistance, 5x Grace & Stage 0 Trial Loaner
# ==============================================================================
func _test_milestone18_adaptive_assist_grace_and_loaner() -> void:
	# 1) Early Tier-1 Grace (4.5s window, 1.10x SCR retained, 3x re-ignite) & Forgiving Rally Fever Decay
	var sim_g := GameSim.new()
	sim_g.load_incremental_stage(0, 0, 1, false)
	sim_g.phase = VoxelTypes.GamePhase.PLAYING
	var g_evs: Array[Dictionary] = []
	var gt1: int = sim_g.combo_momentum.evaluate_combo(sim_g, 5, Vector3.ZERO, g_evs)
	sim_g.combo_momentum.evaluate_combo(sim_g, 0, Vector3.ZERO, g_evs)
	var grace_snap: Dictionary = sim_g.combo_momentum.get_snapshot()
	var grace_started_ok: bool = (
		gt1 == 1
		and sim_g.combo_momentum.tier == 0
		and bool(grace_snap.get("grace_active", false))
		and is_equal_approx(float(grace_snap.get("grace_timer", 0.0)), 4.5)
		and is_equal_approx(sim_g.combo_momentum.get_scrap_mult(), 1.10)
	)
	sim_g.combo_momentum.step(2.0)
	var reignite_t: int = sim_g.combo_momentum.evaluate_combo(sim_g, 3, Vector3.ZERO, g_evs)
	var reignite_ok: bool = (reignite_t == 1 and not sim_g.combo_momentum.grace_active)

	# Forgiving Rally Fever decay below 3.0x: 8.0s grace, then 0.12/s
	var econ_rf := EconomyStateScript.new()
	econ_rf.rally_fever = 2.0
	econ_rf._rally_idle_timer = 0.0
	econ_rf.tick(7.0)
	var rf_grace_ok: bool = is_equal_approx(econ_rf.rally_fever, 2.0)
	econ_rf.tick(1.0)
	econ_rf.tick(1.0) # 1.0s past 8.0s grace -> 2.0 - 0.12 = 1.88
	var rf_rate_ok: bool = absf(econ_rf.rally_fever - 1.88) < 0.02
	_assert(
		grace_started_ok and reignite_ok and rf_grace_ok and rf_rate_ok,
		"M18 5x Early Grace & Rally Fever Decay: grace=%s reignite3x=%s rfGrace7s=%s rfDecay=%.2f"
		% [str(grace_started_ok), str(reignite_ok), str(rf_grace_ok), econ_rf.rally_fever]
	)

	# 2) 3-Stage Adaptive Demolition Assistance (M21D <20s cleanup: 8s Highlight -> 14s Homing -> 19s Auto-Arm + Boss Guard)
	var sim_aa := GameSim.new()
	sim_aa.load_incremental_stage(0, 0, 1, false)
	sim_aa.phase = VoxelTypes.GamePhase.PLAYING
	var assist_consts_ok: bool = (
		is_equal_approx(sim_aa.finisher.ASSIST_HIGHLIGHT_SEC, 8.0)
		and is_equal_approx(sim_aa.finisher.ASSIST_HOMING_SEC, 14.0)
		and is_equal_approx(sim_aa.finisher.ASSIST_AUTO_ARM_SEC, 19.0)
		and sim_aa.finisher.ASSIST_AUTO_ARM_SEC < 20.0
	)
	# Shatter all cores except 1 while keeping destruction < 60%
	var core_wps: Array[Vector3] = sim_aa.grid.get_core_world_positions()
	for ci: int in range(maxi(0, core_wps.size() - 1)):
		sim_aa.grid.damage_cell(sim_aa.grid.world_to_cell(core_wps[ci]), 999, true)
	var aa_evs: Array[Dictionary] = []
	sim_aa.finisher.step_adaptive_assist(sim_aa.grid, VoxelTypes.GamePhase.PLAYING, 8.1, aa_evs, null)
	var stg1_ok: bool = (sim_aa.finisher.assist_stage == 1 and not aa_evs.is_empty() and str(aa_evs[aa_evs.size() - 1].get("type", "")) == "last_core_highlighted")
	aa_evs.clear()
	sim_aa.finisher.step_adaptive_assist(sim_aa.grid, VoxelTypes.GamePhase.PLAYING, 6.0, aa_evs, null)
	var stg2_ok: bool = (sim_aa.finisher.assist_stage == 2 and not aa_evs.is_empty() and str(aa_evs[aa_evs.size() - 1].get("type", "")) == "last_core_homing_active")

	# Verify apply_adaptive_homing bends outbound ball toward last_core_pos while preserving exact speed
	var b0: VoxelTypes.BallState = sim_aa.balls[0]
	b0.active = true
	b0.pos = sim_aa.finisher.last_core_pos + Vector3(3.5, 0.0, 12.0)
	b0.vel = Vector3(0.0, 0.0, -30.0)
	b0.speed = 30.0
	var to_core0: Vector3 = (sim_aa.finisher.last_core_pos - b0.pos).normalized()
	var dot_before: float = b0.vel.normalized().dot(to_core0)
	var curved_cnt: int = sim_aa.finisher.apply_adaptive_homing(sim_aa.balls, 0.1)
	var dot_after: float = b0.vel.normalized().dot(to_core0)
	var homing_ok: bool = (curved_cnt >= 1 and dot_after > dot_before and absf(b0.vel.length() - 30.0) < 0.01)

	# 19s (<20s) -> auto-arms Finisher with adaptive_fallback == true -> next hit finishes stage
	aa_evs.clear()
	sim_aa.finisher.step_adaptive_assist(sim_aa.grid, VoxelTypes.GamePhase.PLAYING, 5.0, aa_evs, null)
	var stg3_ok: bool = (
		sim_aa.finisher.assist_stage == 3
		and sim_aa.finisher.armed
		and not aa_evs.is_empty()
		and str(aa_evs[aa_evs.size() - 1].get("type", "")) == "finisher_armed"
		and bool(aa_evs[aa_evs.size() - 1].get("adaptive_fallback", false))
	)
	var exec_ok: bool = sim_aa.finisher.try_execute_on_hit(sim_aa, sim_aa.finisher.target_pos, aa_evs) and sim_aa.grid.remaining_cores == 0

	# Boss > 1 component guard blocks adaptive assist
	var sim_ab := GameSim.new()
	sim_ab.load_incremental_stage(9, 2, 2, false)
	sim_ab.phase = VoxelTypes.GamePhase.PLAYING
	var b_wps: Array[Vector3] = sim_ab.grid.get_core_world_positions()
	for bi: int in range(maxi(0, b_wps.size() - 1)):
		sim_ab.grid.damage_cell(sim_ab.grid.world_to_cell(b_wps[bi]), 999, true)
	var ab_evs: Array[Dictionary] = []
	sim_ab.finisher.step_adaptive_assist(sim_ab.grid, VoxelTypes.GamePhase.PLAYING, 25.0, ab_evs, sim_ab.boss)
	var boss_guard_ok: bool = (sim_ab.finisher.assist_stage == 0 and not sim_ab.finisher.armed)
	_assert(
		assist_consts_ok and stg1_ok and stg2_ok and homing_ok and stg3_ok and exec_ok and boss_guard_ok,
		"M18+M21D Adaptive Demolition Assist (<20s): 8s=%s 14s=%s homing=%s(%.3f->%.3f) 19sArm=%s exec=%s bossGuard=%s"
		% [str(stg1_ok), str(stg2_ok), str(homing_ok), dot_before, dot_after, str(stg3_ok), str(exec_ok), str(boss_guard_ok)]
	)

	# 3) Stage 0 Trial Loaner Automation (3-swing deploy, fire w/ 0 econ mutation, crew hire cancel, 18s deploy & 75s expiry)
	var sim_ln := GameSim.new()
	sim_ln.load_incremental_stage(0, 0, 1, false)
	sim_ln.phase = VoxelTypes.GamePhase.PLAYING
	sim_ln.workers.reset_loaner()
	for _sw: int in range(3):
		sim_ln.workers.record_player_swing()
	var saw_ln_deploy: bool = false
	for _t: int in range(60): # 0.5s -> deploys + fires >= 1 pitch
		for ev: Dictionary in sim_ln.step(DT):
			if str(ev.get("type", "")) == "loaner_crew_deployed":
				saw_ln_deploy = true
	var ln_active_ok: bool = (
		saw_ln_deploy
		and sim_ln.workers.is_loaner_active()
		and sim_ln.workers.crew[WorkerSimScript.SLOT_CANNON_START].active
		and sim_ln.workers.loaner_shots_fired >= 1
		and sim_ln.economy.get_level("crew_pitching_cannon") == 0
		and sim_ln.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) == 0
	)
	# Buying permanent crew deactivates loaner immediately
	sim_ln.economy.scrap = 1e6
	sim_ln.economy.try_buy("crew_rookie_batter")
	sim_ln.step(DT)
	var ln_cancel_ok: bool = not sim_ln.workers.is_loaner_active()

	# Time trigger (18s) + expiry at 75s emitting loaner_crew_expired
	var sim_ln2 := GameSim.new()
	sim_ln2.load_incremental_stage(0, 0, 1, false)
	sim_ln2.phase = VoxelTypes.GamePhase.PLAYING
	sim_ln2.workers.reset_loaner()
	sim_ln2.workers.loaner_stage_elapsed = 17.95
	var ln2_time_deploy: bool = false
	for _t: int in range(12):
		for ev: Dictionary in sim_ln2.step(DT):
			if str(ev.get("type", "")) == "loaner_crew_deployed":
				ln2_time_deploy = true
	sim_ln2.workers.loaner_timer = 0.05
	var ln2_expired_ev: bool = false
	for _t: int in range(12):
		for ev: Dictionary in sim_ln2.step(DT):
			if str(ev.get("type", "")) == "loaner_crew_expired":
				ln2_expired_ev = true
	var ln2_exp_ok: bool = ln2_time_deploy and ln2_expired_ev and not sim_ln2.workers.is_loaner_active()
	_assert(
		ln_active_ok and ln_cancel_ok and ln2_exp_ok,
		"M18 Stage 0 Trial Loaner: swingDeploy/fire/0econ=%s(shots=%d) crewCancel=%s time18s/expire75s=%s"
		% [str(ln_active_ok), sim_ln.workers.loaner_shots_fired, str(ln_cancel_ok), str(ln2_exp_ok)]
	)


# ==============================================================================
# Milestone 19: Emergent Projectile Synergies (6 Combos) & Chemistry Codex
# ==============================================================================
func _test_milestone19_projectile_synergies_and_codex() -> void:
	# 1) Single-source catalog exposes all 6 canonical synergies
	var cat: Array[Dictionary] = ProjectileSynergySystemScript.get_catalog()
	var cat_ids: Array[String] = []
	for item: Dictionary in cat:
		cat_ids.append(str(item.get("id", "")))
	var cat_ok: bool = (
		cat.size() == 6
		and cat_ids.has("THERMAL_FRACTURE")
		and cat_ids.has("HYDRO_ARC")
		and cat_ids.has("SINGULARITY_DETONATION")
		and cat_ids.has("MOLTEN_TUNNELER")
		and cat_ids.has("CRYO_SHATTER")
		and cat_ids.has("CLUSTER_BARRAGE")
	)

	# 2) Trigger all 6 synergies end-to-end on a live GameSim
	var sim_s := GameSim.new()
	sim_s.load_incremental_stage(0, 0, 1, false)
	sim_s.grid.clear()
	sim_s.grid.fill_box(0, 0, 0, sim_s.grid.width - 1, 0, sim_s.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_s.grid.fill_box(16, 1, 20, 48, 16, 44, VoxelPalettes.MAT_BRICK_RED)
	sim_s.grid.set_voxel(4, 1, 8, VoxelPalettes.MAT_CORE_MAGENTA)
	sim_s.grid._rebuild_core_clusters()
	sim_s.phase = VoxelTypes.GamePhase.PLAYING
	sim_s.synergies.reset()
	var b := sim_s.balls[0]
	b.active = true
	b.speed = 26.0
	b.vel = Vector3(0.0, 0.0, -26.0)
	b.dmg_mult = 1.0
	b.overcharged = false
	b.meteor = false
	b.pierce_charges = 0
	b.is_split_echo = false
	b.split_gen = 0
	b.crater_bonus = 0.0
	var syn_evs: Array[Dictionary] = []

	# 2a) THERMAL_FRACTURE (Fire + Ice) -> leaves WATER primer -> chains directly into HYDRO_ARC (Electric + Water)
	var c_tf := Vector3i(28, 8, 42)
	var p_tf: Vector3 = sim_s.grid.cell_to_world_center(c_tf)
	sim_s.synergies.process_impact(sim_s, b, c_tf, p_tf, VoxelTypes.Element.FIRE, "", syn_evs, sim_s._ingestor)
	var sid_tf: String = sim_s.synergies.process_impact(sim_s, b, c_tf, p_tf, VoxelTypes.Element.FROST, "", syn_evs, sim_s._ingestor)
	var c_ha := Vector3i(33, 8, 42)
	var p_ha: Vector3 = sim_s.grid.cell_to_world_center(c_ha)
	var sid_ha: String = sim_s.synergies.process_impact(sim_s, b, c_ha, p_ha, VoxelTypes.Element.LIGHTNING, "", syn_evs, sim_s._ingestor)
	var ha_arcs: int = 0
	for ev: Dictionary in syn_evs:
		if str(ev.get("type", "")) == "projectile_synergy" and str(ev.get("synergy_id", "")) == "HYDRO_ARC":
			var ap: Variant = ev.get("arc_points", PackedVector3Array())
			if ap is PackedVector3Array:
				ha_arcs = (ap as PackedVector3Array).size()

	# 2b) SINGULARITY_DETONATION (Gravity + Explosive) -> implode -> 0.28s step -> detonate super-crater + Scrap
	syn_evs.clear()
	var c_sd := Vector3i(36, 8, 40)
	var p_sd: Vector3 = sim_s.grid.cell_to_world_center(c_sd)
	b.overcharged = true
	var sid_sd: String = sim_s.synergies.process_impact(sim_s, b, c_sd, p_sd, BalanceConfigScript.ELEM_VOID, "void_singularity", syn_evs, sim_s._ingestor)
	b.overcharged = false
	var sd_implode: bool = false
	for ev: Dictionary in syn_evs:
		if str(ev.get("type", "")) == "projectile_synergy" and str(ev.get("synergy_id", "")) == "SINGULARITY_DETONATION" and str(ev.get("phase", "")) == "implode":
			sd_implode = true
	var sd_detonate: bool = false
	var sd_vox: int = 0
	var sd_scrap: float = 0.0
	for _t: int in range(42): # 0.35s > 0.28s delay
		for ev: Dictionary in sim_s.step(DT):
			if str(ev.get("type", "")) == "projectile_synergy" and str(ev.get("synergy_id", "")) == "SINGULARITY_DETONATION" and str(ev.get("phase", "")) == "detonate":
				sd_detonate = true
				sd_vox = int(ev.get("destroyed_count", 0))
				sd_scrap = float(ev.get("bonus_scrap", 0.0))

	# 2c) MOLTEN_TUNNELER (Drill + Fire) -> bores forward with tunnel_end
	syn_evs.clear()
	var c_mt := Vector3i(22, 8, 43)
	var p_mt: Vector3 = sim_s.grid.cell_to_world_center(c_mt)
	b.pierce_charges = 1
	b.speed = 34.0
	b.vel = Vector3(0.0, 0.0, -34.0)
	var sid_mt: String = sim_s.synergies.process_impact(sim_s, b, c_mt, p_mt, VoxelTypes.Element.FIRE, "", syn_evs, sim_s._ingestor)
	b.pierce_charges = 0
	b.speed = 26.0
	b.vel = Vector3(0.0, 0.0, -26.0)
	var mt_ok: bool = false
	for ev: Dictionary in syn_evs:
		if str(ev.get("type", "")) == "projectile_synergy" and str(ev.get("synergy_id", "")) == "MOLTEN_TUNNELER":
			var tend: Vector3 = ev.get("tunnel_end", p_mt)
			mt_ok = (tend.distance_to(p_mt) > 2.0 and int(ev.get("destroyed_count", 0)) > 0)

	# 2d) CRYO_SHATTER (Ice + Heavy) -> shatters brittle lattice + bonus Scrap
	syn_evs.clear()
	var c_cs := Vector3i(42, 8, 40)
	var p_cs: Vector3 = sim_s.grid.cell_to_world_center(c_cs)
	b.dmg_mult = 2.5
	var sid_cs: String = sim_s.synergies.process_impact(sim_s, b, c_cs, p_cs, VoxelTypes.Element.FROST, "std_wrecking_ball", syn_evs, sim_s._ingestor)
	b.dmg_mult = 1.0
	var cs_ok: bool = false
	for ev: Dictionary in syn_evs:
		if str(ev.get("type", "")) == "projectile_synergy" and str(ev.get("synergy_id", "")) == "CRYO_SHATTER":
			cs_ok = (int(ev.get("destroyed_count", 0)) > 0 and float(ev.get("bonus_scrap", 0.0)) > 0.0)

	# 2e) CLUSTER_BARRAGE (Splitter + Explosive) -> 5 staggered sub-munitions with sub_positions
	syn_evs.clear()
	var c_cb := Vector3i(30, 10, 34)
	var p_cb: Vector3 = sim_s.grid.cell_to_world_center(c_cb)
	b.is_split_echo = true
	b.overcharged = true
	var sid_cb: String = sim_s.synergies.process_impact(sim_s, b, c_cb, p_cb, VoxelTypes.Element.NONE, "", syn_evs, sim_s._ingestor)
	b.is_split_echo = false
	b.overcharged = false
	var cb_subs: int = 0
	for ev: Dictionary in syn_evs:
		if str(ev.get("type", "")) == "projectile_synergy" and str(ev.get("synergy_id", "")) == "CLUSTER_BARRAGE":
			var sp: Variant = ev.get("sub_positions", PackedVector3Array())
			if sp is PackedVector3Array:
				cb_subs = (sp as PackedVector3Array).size()
	var cb_blasts: int = 0
	for _t: int in range(60): # 0.5s -> 5 staggered sub-munitions
		for ev: Dictionary in sim_s.step(DT):
			if str(ev.get("type", "")) == "explosion":
				cb_blasts += 1

	# 3) CollectionTracker discovery, repeat count, +12% mastery mult in EconomyState & 5-currency lock
	var repeat_new: bool = sim_s.economy.collection.record_synergy("THERMAL_FRACTURE")
	var tf_cnt: int = sim_s.economy.collection.get_synergy_count("THERMAL_FRACTURE")
	var syn_mult: float = sim_s.economy.collection.get_synergy_scrap_mult()
	sim_s.economy.recompute_stats()
	var base_econ := EconomyStateScript.new()
	base_econ.recompute_stats()
	var mult_applied: bool = absf((sim_s.economy.cached_scrap_mult / maxf(0.001, base_econ.cached_scrap_mult)) - 1.12) < 0.01
	var mus_sum: Dictionary = sim_s.economy.collection.get_museum_summary(sim_s.economy)
	var mus_syn: Dictionary = mus_sum.get("synergies", {}) as Dictionary
	var codex_ok: bool = (
		sim_s.economy.collection.synergies_discovered.size() == 6
		and not repeat_new
		and tf_cnt >= 2
		and is_equal_approx(syn_mult, 1.12)
		and mult_applied
		and int(mus_syn.get("found", 0)) == 6
		and int(mus_syn.get("total", 0)) == 6
		and CurrencyLedgerScript.IDS.size() == 5
	)
	_assert(
		cat_ok
		and sid_tf == "THERMAL_FRACTURE"
		and sid_ha == "HYDRO_ARC" and ha_arcs >= 2
		and sid_sd == "SINGULARITY_DETONATION" and sd_implode and sd_detonate and sd_vox > 0 and sd_scrap > 0.0
		and sid_mt == "MOLTEN_TUNNELER" and mt_ok
		and sid_cs == "CRYO_SHATTER" and cs_ok
		and sid_cb == "CLUSTER_BARRAGE" and cb_subs == 5 and cb_blasts >= 5
		and codex_ok,
		"M19 Projectile Synergies & Codex: cat=6 TF->HA(%darcs) SD(imp/det %dvox/+%.0fSCR) MT=%s CS=%s CB(%dsubs/%dblasts) codex=6/6(+12%%)"
		% [ha_arcs, sd_vox, sd_scrap, str(mt_ok), str(cs_ok), cb_subs, cb_blasts]
	)


# ==============================================================================
# Milestone 20: The Batting Cage, Auto-Foreman Queue & QoL Power Suite
# ==============================================================================
func _test_milestone20_batting_cage_foreman_queue_and_qol() -> void:
	# 1) BattingCageState: stages, unlimited balls (10), locked element gating, slow-mo & A vs B delta
	var sim_bc := GameSim.new()
	sim_bc.economy.highest_stage_cleared = 9
	var avail: Array[Dictionary] = BattingCageStateScript.get_available_stages(sim_bc.economy)
	var avail_ok: bool = (avail.size() == 10 and bool(avail[9].get("is_boss", false)))

	var start_r: Dictionary = sim_bc.batting_cage.start(sim_bc, 0)
	for _t: int in range(120):
		sim_bc.step(DT)
	var unlim_cnt: int = sim_bc._count_active_balls()
	var unlim_ok: bool = (bool(start_r.get("ok", false)) and sim_bc.batting_cage.active and unlim_cnt >= 10)

	# Locked element gating (Poison/Void blocked until unlocked; Fire allowed)
	var blk_p: int = sim_bc.batting_cage.set_forced_element(sim_bc, BalanceConfigScript.ELEM_POISON)
	var blk_v: int = sim_bc.batting_cage.set_forced_element(sim_bc, BalanceConfigScript.ELEM_VOID)
	var ok_f: int = sim_bc.batting_cage.set_forced_element(sim_bc, VoxelTypes.Element.FIRE)
	sim_bc.economy.levels["elem_poison_unlock"] = 1
	sim_bc.economy.recompute_stats()
	var ok_p: int = sim_bc.batting_cage.set_forced_element(sim_bc, BalanceConfigScript.ELEM_POISON)
	var elem_gate_ok: bool = (blk_p == -1 and blk_v == -1 and ok_f == VoxelTypes.Element.FIRE and ok_p == BalanceConfigScript.ELEM_POISON)

	# Slow-mo scaling & A vs B comparison surviving reset_structure()
	var sm_half: float = sim_bc.batting_cage.set_slow_mo(0.5)
	var sm_qtr: float = sim_bc.batting_cage.set_slow_mo(0.25)
	var sm_one: float = sim_bc.batting_cage.set_slow_mo(1.0)
	sim_bc.batting_cage.dps = 100.0
	sim_bc.batting_cage.voxels_per_sec = 50.0
	sim_bc.batting_cage.peak_dps = 150.0
	sim_bc.batting_cage.capture_baseline_a(sim_bc)
	sim_bc.batting_cage.reset_structure(sim_bc)
	var base_kept: bool = not sim_bc.batting_cage.baseline_a.is_empty()
	sim_bc.batting_cage.dps = 150.0
	sim_bc.batting_cage.voxels_per_sec = 75.0
	sim_bc.batting_cage.peak_dps = 225.0
	var cmp: Dictionary = sim_bc.batting_cage.get_comparison()
	var cmp_ok: bool = (
		base_kept
		and bool(cmp.get("has_baseline", false))
		and absf(float(cmp.get("dps_delta_pct", 0.0)) - 50.0) < 0.1
		and absf(float(cmp.get("vps_delta_pct", 0.0)) - 50.0) < 0.1
	)
	sim_bc.batting_cage.stop()
	_assert(
		avail_ok and unlim_ok and elem_gate_ok and is_equal_approx(sm_half, 0.5) and is_equal_approx(sm_qtr, 0.25) and is_equal_approx(sm_one, 1.0) and cmp_ok,
		"M20 BattingCageState: stages=%d unlimBalls=%d elemGate=%s slowMo=0.5/0.25/1.0 cmpDelta=+%.1f%%"
		% [avail.size(), unlim_cnt, str(elem_gate_ok), float(cmp.get("dps_delta_pct", 0.0))]
	)

	# 2) AutoForeman Purchase Queue (<= 8, holds Scrap for head, buys & pops with from_queue=true)
	var econ_q := EconomyStateScript.new()
	econ_q.demolition_permits = 20
	econ_q.ledger.grant_raw("permits", 20.0, "test")
	econ_q.try_buy_prestige_node("pt_auto_foreman")
	var fm := AutoForemanScript.new()
	fm.enabled = true
	fm.min_reserve_pct = 0.0
	var enq1: bool = fm.enqueue_upgrade("crew_pitching_cannon")
	var enq2: bool = fm.enqueue_upgrade("crew_rookie_batter")
	# Give 1000 SCR (enough for rookie_batter=150, NOT enough for pitching_cannon=3000) -> must HOLD!
	econ_q.scrap = 1000.0
	var hold_evs: Array[Dictionary] = fm.step(econ_q, 10.0)
	var held_ok: bool = (hold_evs.is_empty() and econ_q.get_level("crew_rookie_batter") == 0 and fm.purchase_queue.size() == 2)
	# Give 10000 SCR -> buys pitching_cannon from_queue & pops head
	econ_q.scrap = 10000.0
	var buy_evs: Array[Dictionary] = fm.step(econ_q, 10.0)
	var buy_res: Dictionary = buy_evs[0] if not buy_evs.is_empty() else {}
	var q_buy_ok: bool = (
		bool(buy_res.get("from_queue", false))
		and str(buy_res.get("id", "")) == "crew_pitching_cannon"
		and fm.purchase_queue.size() == 1
		and fm.purchase_queue[0] == "crew_rookie_batter"
	)
	for _k: int in range(12):
		fm.enqueue_upgrade("upg_ball_dmg")
	var q_cap_ok: bool = (fm.purchase_queue.size() == AutoForemanScript.MAX_QUEUE_LEN)
	fm.dequeue_at(0)
	fm.clear_queue()
	_assert(
		enq1 and enq2 and held_ok and q_buy_ok and q_cap_ok and fm.purchase_queue.is_empty(),
		"M20 AutoForeman Purchase Queue: hold=%s buyFromQueue=%s cap8=%s clear=true"
		% [str(held_ok), str(q_buy_ok), str(q_cap_ok)]
	)

	# 3) Pinned Upgrades (<= 2 FIFO), 3-Slot Build Presets & UpgradePreview ETA / Ascension Preview
	var econ_p := EconomyStateScript.new()
	econ_p.toggle_pin_upgrade("upg_ball_dmg")
	econ_p.toggle_pin_upgrade("crew_rookie_batter")
	econ_p.toggle_pin_upgrade("crew_pitching_cannon") # FIFO evicts upg_ball_dmg
	var pins: Array[String] = econ_p.get_pinned_upgrades()
	var pins_ok: bool = (pins.size() == 2 and not econ_p.is_upgrade_pinned("upg_ball_dmg") and econ_p.is_upgrade_pinned("crew_pitching_cannon"))
	econ_p.toggle_pin_upgrade("crew_rookie_batter")
	pins_ok = pins_ok and econ_p.get_pinned_upgrades().size() == 1

	# Build presets: save & apply owned gear, reject unowned gear
	econ_p.grant_equipment("eq_bat_demo_order")
	econ_p.equip_item("eq_bat_demo_order")
	econ_p.foreman_config["priority"] = "elemental"
	var p_saved: Dictionary = econ_p.save_build_preset(0, "Fire Build")
	econ_p.unequip_slot("bat")
	econ_p.foreman_config["priority"] = "balanced"
	var p_applied: bool = econ_p.apply_build_preset(0)
	var preset_ok: bool = (
		not p_saved.is_empty()
		and p_applied
		and econ_p.get_equipped_item("bat") == "eq_bat_demo_order"
		and str(econ_p.foreman_config.get("priority", "")) == "elemental"
	)
	# Inject unowned bat into preset slot 1 -> must NOT equip unowned item
	econ_p.meta.build_presets[1] = {"label": "Fake", "character_id": "ace", "equipped_gear": {"bat": "eq_bat_rebar_club"}, "active_evolutions": {}, "foreman": {}}
	econ_p.unequip_slot("bat")
	econ_p.apply_build_preset(1)
	var unowned_blk_ok: bool = (econ_p.get_equipped_item("bat").is_empty() and econ_p.active_character_id == "slugger")

	# UpgradePreview ETA formatting & Ascension Preview
	var eta_ok: bool = (
		UpgradePreviewScript.format_eta_short(0.0, true) == "READY!"
		and UpgradePreviewScript.format_eta_short(14.0, false) == "~14s"
		and UpgradePreviewScript.format_eta_short(130.0, false) == "~2m 10s"
	)
	econ_p.highest_stage_cleared = 5
	econ_p.lifetime_scrap = 1.5e8
	econ_p.run_scrap = 1.5e8
	var asc_prev: Dictionary = UpgradePreviewScript.compute_ascension_preview(econ_p)
	var asc_prev_ok: bool = (
		bool(asc_prev.get("can_ascend", false))
		and int(asc_prev.get("permits_gain", 0)) >= 1
		and int(asc_prev.get("starting_rookies", 0)) >= 1
		and float(asc_prev.get("starting_scrap", 0.0)) >= 200.0
		and float(asc_prev.get("veteran_blitz_mult", 1.0)) >= 1.34
		and not str(asc_prev.get("retained_summary", "")).is_empty()
		and not str(asc_prev.get("reset_summary", "")).is_empty()
		and CurrencyLedgerScript.IDS.size() == 5
	)
	_assert(
		pins_ok and preset_ok and unowned_blk_ok and eta_ok and asc_prev_ok,
		"M20 QoL Suite: pinsFIFO=%s presets=%s unownedBlk=%s eta=%s ascPreview(permits=%d blitz=%.2fx)=%s"
		% [str(pins_ok), str(preset_ok), str(unowned_blk_ok), str(eta_ok), int(asc_prev.get("permits_gain", 0)), float(asc_prev.get("veteran_blitz_mult", 1.0)), str(asc_prev_ok)]
	)


# ==============================================================================
# Milestone 21 — Release 21A (Weight): Velocity, Crater Ladder, Windows & 4-Tier Collapse
# ==============================================================================
func _test_milestone21a_weight_velocity_windows_and_collapse() -> void:
	# 1) Deliberate starter velocity (snappy player/swing preserved) & 21A crater ladder
	var bal: Dictionary = BalanceConfigScript.TEMPO_PRESETS[VoxelTypes.TempoPreset.BALANCED]
	var vel_ok: bool = (
		is_equal_approx(float(bal.get("outbound_base_speed", 0.0)), 14.8)
		and is_equal_approx(float(bal.get("run_speed", 0.0)), 12.8)
		and is_equal_approx(float(bal.get("sweet_spot_window", 0.0)), 0.068)
		and is_equal_approx(BalanceConfigScript.CRATER_RADIUS_STANDARD, 1.45)
		and is_equal_approx(BalanceConfigScript.CRATER_RADIUS_CHARGED, 2.45)
		and is_equal_approx(BalanceConfigScript.CRATER_RADIUS_PERFECT, 3.25)
		and is_equal_approx(BalanceConfigScript.CRATER_RADIUS_METEOR, 5.4)
		and is_equal_approx(BalanceConfigScript.CRATER_RADIUS_CATACLYSM, 8.5)
	)
	var ladder_counts: Array[int] = []
	var radii: Array[float] = [
		BalanceConfigScript.CRATER_RADIUS_STANDARD,
		BalanceConfigScript.CRATER_RADIUS_CHARGED,
		BalanceConfigScript.CRATER_RADIUS_PERFECT,
		BalanceConfigScript.CRATER_RADIUS_METEOR,
		BalanceConfigScript.CRATER_RADIUS_CATACLYSM,
	]
	var pwrs: Array[float] = [14.0, 22.0, 30.0, 52.0, 88.0]
	for k: int in range(radii.size()):
		var gl := VoxelGrid.new()
		gl.set_plot_tier(0)
		gl.clear()
		gl.fill_box(0, 0, 0, gl.width - 1, 0, gl.depth - 1, VoxelPalettes.MAT_BEDROCK)
		gl.fill_box(16, 1, 16, 48, 22, 48, VoxelPalettes.MAT_BRICK_RED)
		var cr: Dictionary = gl.carve_crater(gl.cell_to_world_center(Vector3i(32, 11, 32)), radii[k], pwrs[k], VoxelTypes.Element.NONE, 2100 + k)
		ladder_counts.append(int(cr.get("destroyed_count", 0)))
	var ladder_ok: bool = (
		ladder_counts[0] >= 6
		and ladder_counts[0] < ladder_counts[1]
		and ladder_counts[1] < ladder_counts[2]
		and ladder_counts[2] < ladder_counts[3]
		and ladder_counts[3] < ladder_counts[4]
	)
	_assert(
		vel_ok and ladder_ok,
		"M21A+M25A Velocity & Crater Ladder: balOut=14.8 run=12.8 sweet=0.068 ladder=%s" % str(ladder_counts)
	)

	# 2) Sympathetic Window Shattering (ImpactResolver)
	var g_win := VoxelGrid.new()
	g_win.set_plot_tier(0)
	g_win.clear()
	g_win.fill_box(0, 0, 0, g_win.width - 1, 0, g_win.depth - 1, VoxelPalettes.MAT_BEDROCK)
	g_win.fill_box(28, 6, 28, 32, 10, 32, VoxelPalettes.MAT_BRICK_RED)
	for gy: int in range(7, 11):
		g_win.set_voxel(33, gy, 30, VoxelPalettes.MAT_GLASS) # 4 near unshielded panes inside r=4.35
	g_win.set_voxel(27, 8, 30, VoxelPalettes.MAT_GLASS) # near shielded pane -> must survive
	g_win.flags[g_win.idx(27, 8, 30)] |= VoxelTypes.FLAG_SHIELDED
	g_win.set_voxel(42, 8, 30, VoxelPalettes.MAT_GLASS) # distant pane -> must survive
	var win_evs: Array[Dictionary] = []
	ImpactResolverScript._shatter_nearby_windows(g_win, Vector3i(30, 8, 30), g_win.cell_to_world_center(Vector3i(30, 8, 30)), 3.0, win_evs)
	var fwd_evs: Array[Dictionary] = []
	ImpactResolverScript.forward_tactical_events(win_evs, fwd_evs)
	var ws_ev: Dictionary = fwd_evs[0] if not fwd_evs.is_empty() else {}
	var ws_pos: Variant = ws_ev.get("positions", PackedVector3Array())
	var ws_ok: bool = (
		str(ws_ev.get("type", "")) == "window_shatter"
		and int(ws_ev.get("count", 0)) == 4
		and ws_pos is PackedVector3Array and (ws_pos as PackedVector3Array).size() == 4
		and g_win.materials[g_win.idx(33, 8, 30)] == 0
		and g_win.materials[g_win.idx(27, 8, 30)] == VoxelPalettes.MAT_GLASS
		and g_win.materials[g_win.idx(42, 8, 30)] == VoxelPalettes.MAT_GLASS
	)
	_assert(
		ws_ok,
		"M21A Sympathetic Window Shatter: shattered=%d/4 shieldedIntact=true distantIntact=true forwarded=true"
		% int(ws_ev.get("count", 0))
	)

	# 3) 4-Tier Physical Collapse Hierarchy (FallingBodyPool)
	var d60: float = FallingBodyPoolScript.get_expected_collapse_duration(60)
	var d150: float = FallingBodyPoolScript.get_expected_collapse_duration(150)
	var d350: float = FallingBodyPoolScript.get_expected_collapse_duration(350)
	var dur_ok: bool = (d60 >= 0.5 and d60 <= 1.8 and d150 >= 2.0 and d150 <= 4.0 and d350 >= 3.0 and d350 <= 6.0)
	var pool21: Node3D = FallingBodyPoolScript.new()
	var g_c21 := VoxelGrid.new()
	g_c21.set_plot_tier(0)
	g_c21.clear()
	g_c21.fill_box(0, 0, 0, g_c21.width - 1, 0, g_c21.depth - 1, VoxelPalettes.MAT_BEDROCK)
	var c_base: Vector3 = g_c21.cell_to_world_center(Vector3i(30, 8, 30))
	var pts21 := PackedVector3Array()
	var cols21 := PackedColorArray()
	for k: int in range(120):
		pts21.append(c_base + Vector3(float(k % 4) * 0.4, float((k / 4) % 6) * 0.4, 0.0))
		cols21.append(Color.ORANGE_RED)
	pool21.spawn_from_collapse_event({
		"pos": c_base, "count": 120, "dominant_mat": VoxelTypes.AudioMaterial.STONE,
		"spread_x": 2.2, "positions": pts21, "colors": cols21, "mesh_arrays": [], "core_cells": PackedInt32Array(),
	}, c_base)
	var t_creak: int = -1
	var t_joint: int = -1
	var t_loose: int = -1
	var t_crack: int = -1
	for tick: int in range(450):
		for ev: Dictionary in pool21.step(g_c21, DT):
			var et: String = str(ev.get("type", ""))
			if et == "collapse_creak" and t_creak < 0:
				t_creak = tick
			elif et == "collapse_joint_dust" and t_joint < 0:
				t_joint = tick
			elif et == "collapse_loose_bricks" and t_loose < 0:
				t_loose = tick
			elif et == "collapse_section_crack" and t_crack < 0:
				t_crack = tick
	pool21.free()
	var seq_ok: bool = (t_creak >= 0 and t_joint >= 0 and t_loose >= 0 and t_crack > t_loose)
	_assert(
		dur_ok and seq_ok,
		"M21A 4-Tier Collapse Hierarchy: d60=%.2fs d150=%.2fs d350=%.2fs ticks(creak=%d joint=%d loose=%d crack=%d) (0 leaks)"
		% [d60, d150, d350, t_creak, t_joint, t_loose, t_crack]
	)


# ==============================================================================
# Milestone 21 — Release 21B (Progression): Upgrade Milestones, Speed Control & Crew Roles
# ==============================================================================
func _test_milestone21b_progression_milestones_speed_and_crew() -> void:
	# 1) UpgradeMilestones: next milestone, unlocked milestones & combat bonuses
	var next_m: Dictionary = UpgradeMilestonesScript.get_next_milestone("upg_ball_dmg", 7)
	var next_ok: bool = (
		int(next_m.get("level", 0)) == 10
		and str(next_m.get("name", "")) == "First-Layer Penetration"
		and int(next_m.get("remaining", 0)) == 3
	)
	var econ_m := EconomyStateScript.new()
	econ_m.levels["upg_ball_dmg"] = 10
	var b10: Dictionary = UpgradeMilestonesScript.compute_combat_bonuses(econ_m)
	econ_m.levels["upg_ball_dmg"] = 15
	var b15: Dictionary = UpgradeMilestonesScript.compute_combat_bonuses(econ_m)
	econ_m.levels["upg_ball_dmg"] = 75
	var b75: Dictionary = UpgradeMilestonesScript.compute_combat_bonuses(econ_m)
	econ_m.levels["upg_ball_dmg"] = 100
	var b100: Dictionary = UpgradeMilestonesScript.compute_combat_bonuses(econ_m)
	var unl100: Array[Dictionary] = UpgradeMilestonesScript.get_unlocked_milestones("upg_ball_dmg", 100)
	var bonus_ok: bool = (
		int(b10.get("pierce_bonus", 0)) >= 1
		and float(b15.get("crater_bonus", 0.0)) >= 0.54
		and int(b75.get("pierce_bonus", 0)) >= 2
		and float(b100.get("crater_bonus", 0.0)) >= 1.39
		and unl100.size() == 7
		and CurrencyLedgerScript.IDS.size() == 5
	)
	# Verify live GameSim syncs milestone bonuses into weapon_solver
	var sim_ms := GameSim.new()
	sim_ms.load_incremental_stage(0, 0, 1, false)
	sim_ms.economy.levels["upg_ball_dmg"] = 15
	sim_ms.economy.recompute_stats()
	sim_ms.step(DT)
	var ws_synced: bool = (sim_ms.weapon_solver._milestone_pierce_bonus >= 1 and sim_ms.weapon_solver._milestone_crater_bonus >= 0.54)
	_assert(
		next_ok and bonus_ok and ws_synced,
		"M21B UpgradeMilestones: next(Lv7)=Lv10(rem=3) bonuses(10/15/75/100)=%s wsSynced=%s curr=5"
		% [str(bonus_ok), str(ws_synced)]
	)

	# 2) SpeedControlSystem: 5 unlock tiers, cycling, 2.8s manual batting grace & Batting Cage isolation
	var econ_sp := EconomyStateScript.new()
	var u0: float = SpeedControlSystemScript.get_max_unlocked_speed(econ_sp)
	econ_sp.total_ascensions = 1
	var u1: float = SpeedControlSystemScript.get_max_unlocked_speed(econ_sp)
	econ_sp.levels["crew_rookie_batter"] = 10
	econ_sp.recompute_stats()
	var u2: float = SpeedControlSystemScript.get_max_unlocked_speed(econ_sp)
	econ_sp.total_ascensions = 3
	var u3: float = SpeedControlSystemScript.get_max_unlocked_speed(econ_sp)
	econ_sp.total_ascensions = 5
	econ_sp.levels["crew_rookie_batter"] = 25
	econ_sp.recompute_stats()
	var u4: float = SpeedControlSystemScript.get_max_unlocked_speed(econ_sp)
	var sp := SpeedControlSystemScript.new()
	var cyc: Array[float] = [
		sp.cycle_speed(econ_sp),
		sp.cycle_speed(econ_sp),
		sp.cycle_speed(econ_sp),
		sp.cycle_speed(econ_sp),
		sp.cycle_speed(econ_sp),
	]
	var cyc_ok: bool = (
		is_equal_approx(cyc[0], 1.5) and is_equal_approx(cyc[1], 2.0)
		and is_equal_approx(cyc[2], 3.0) and is_equal_approx(cyc[3], 4.0)
		and is_equal_approx(cyc[4], 1.0)
	)
	var sim_sp := GameSim.new()
	sim_sp.economy = econ_sp
	sim_sp.speed_ctrl.set_speed(econ_sp, 3.0)
	sim_sp.speed_ctrl.notify_manual_batting()
	var eff_bat: float = sim_sp.speed_ctrl.get_effective_scale(sim_sp, 0.1)
	var eff_after: float = sim_sp.speed_ctrl.get_effective_scale(sim_sp, 3.0)
	sim_sp.batting_cage.active = true
	var eff_cage: float = sim_sp.speed_ctrl.get_effective_scale(sim_sp, 0.01)
	sim_sp.batting_cage.active = false
	_assert(
		is_equal_approx(u0, 1.0) and is_equal_approx(u1, 1.5) and is_equal_approx(u2, 2.0)
		and is_equal_approx(u3, 3.0) and is_equal_approx(u4, 4.0)
		and cyc_ok and is_equal_approx(eff_bat, 1.0) and is_equal_approx(eff_after, 3.0) and is_equal_approx(eff_cage, 1.0),
		"M21B SpeedControlSystem: unlocks=1.0/1.5/2.0/3.0/4.0 cycle=%s batGrace=1.0->3.0 cageIso=1.0" % str(cyc_ok)
	)

	# 3) Enriched Early Crew Support Roles (WorkerSim: Rookie retrieval, Drone salvage, Cannon cadence)
	var econ_cr := EconomyStateScript.new()
	var ret0: float = WorkerSimScript.get_retrieval_speed_mult(econ_cr)
	econ_cr.levels["crew_rookie_batter"] = 1
	var ret1: float = WorkerSimScript.get_retrieval_speed_mult(econ_cr)
	econ_cr.levels["crew_rookie_batter"] = 10
	var ret10: float = WorkerSimScript.get_retrieval_speed_mult(econ_cr)

	var dr0: float = WorkerSimScript.get_drone_salvage_mult(econ_cr)
	econ_cr.levels["crew_magnet_drone"] = 1
	var dr1: float = WorkerSimScript.get_drone_salvage_mult(econ_cr)
	econ_cr.levels["crew_magnet_drone"] = 12
	var dr12: float = WorkerSimScript.get_drone_salvage_mult(econ_cr)

	var ws_cr := WorkerSimScript.new()
	econ_cr.levels["crew_pitching_cannon"] = 1
	econ_cr.recompute_stats()
	var cad1: float = ws_cr.get_cannon_cadence(econ_cr, 1.0)
	econ_cr.levels["crew_pitching_cannon"] = 8
	econ_cr.recompute_stats()
	var cad8: float = ws_cr.get_cannon_cadence(econ_cr, 1.0)
	_assert(
		is_equal_approx(ret0, 1.0) and absf(ret1 - 0.92) < 0.005 and is_equal_approx(ret10, 0.60)
		and is_equal_approx(dr0, 1.0) and absf(dr1 - 1.06) < 0.005 and is_equal_approx(dr12, 1.48)
		and cad1 > cad8,
		"M21B Crew Roles: rookieRet=%.2f/%.2f/%.2f droneSalv=%.2f/%.2f/%.2f cannonCad=%.2fs->%.2fs"
		% [ret0, ret1, ret10, dr0, dr1, dr12, cad1, cad8]
	)


# ==============================================================================
# Milestone 21 — Release 21C (Architecture): 8 Material Grades, 6 Phases & Districts
# ==============================================================================
func _test_milestone21c_architecture_materials_phases_and_districts() -> void:
	# 1) MaterialResistanceSystem: 8 grades, multipliers, penetration tiers & post-impact behaviors
	var grades_ok: bool = (
		MaterialResistanceSystemScript.classify_material(VoxelPalettes.MAT_GLASS) == MaterialResistanceSystemScript.Grade.GLASS
		and MaterialResistanceSystemScript.classify_material(VoxelPalettes.MAT_PLASTER) == MaterialResistanceSystemScript.Grade.PLASTER
		and MaterialResistanceSystemScript.classify_material(VoxelPalettes.MAT_TIMBER_OAK) == MaterialResistanceSystemScript.Grade.WOOD
		and MaterialResistanceSystemScript.classify_material(VoxelPalettes.MAT_BRICK_RED) == MaterialResistanceSystemScript.Grade.BRICK
		and MaterialResistanceSystemScript.classify_material(VoxelPalettes.MAT_CONCRETE) == MaterialResistanceSystemScript.Grade.CONCRETE
		and MaterialResistanceSystemScript.classify_material(VoxelPalettes.MAT_REINFORCED) == MaterialResistanceSystemScript.Grade.REINFORCED
		and MaterialResistanceSystemScript.classify_material(VoxelPalettes.MAT_STEEL_REBAR) == MaterialResistanceSystemScript.Grade.STEEL
		and MaterialResistanceSystemScript.classify_material(VoxelPalettes.MAT_SPEED_ARMOR) == MaterialResistanceSystemScript.Grade.ALLOY
	)
	var dmg_ok: bool = (
		is_equal_approx(MaterialResistanceSystemScript.get_damage_mult(VoxelPalettes.MAT_GLASS, 0), 2.0)
		and is_equal_approx(MaterialResistanceSystemScript.get_damage_mult(VoxelPalettes.MAT_PLASTER, 0), 1.35)
		and MaterialResistanceSystemScript.get_damage_mult(VoxelPalettes.MAT_CONCRETE, 1) > MaterialResistanceSystemScript.get_damage_mult(VoxelPalettes.MAT_CONCRETE, 0)
		and MaterialResistanceSystemScript.get_damage_mult(VoxelPalettes.MAT_SPEED_ARMOR, 0, VoxelTypes.Element.FIRE) > MaterialResistanceSystemScript.get_damage_mult(VoxelPalettes.MAT_SPEED_ARMOR, 0, VoxelTypes.Element.NONE) * 1.30
	)
	var econ_pen := EconomyStateScript.new()
	var b_pen := VoxelTypes.BallState.new()
	var pt0: int = MaterialResistanceSystemScript.compute_penetration_tier(econ_pen, b_pen)
	econ_pen.levels["upg_ball_dmg"] = 10
	var pt1: int = MaterialResistanceSystemScript.compute_penetration_tier(econ_pen, b_pen)
	econ_pen.total_ascensions = 1
	var pt2: int = MaterialResistanceSystemScript.compute_penetration_tier(econ_pen, b_pen)
	econ_pen.total_ascensions = 2
	var pt3: int = MaterialResistanceSystemScript.compute_penetration_tier(econ_pen, b_pen)
	var pen_ok: bool = (
		pt0 == 0 and pt1 == 1 and pt2 == 2 and pt3 == 3
		and MaterialResistanceSystemScript.get_overpenetration_depth(2) == 1
		and MaterialResistanceSystemScript.get_overpenetration_depth(3) == 3
	)

	var gm := VoxelGrid.new()
	gm.set_plot_tier(0)
	gm.clear()
	gm.fill_box(0, 0, 0, gm.width - 1, 0, gm.depth - 1, VoxelPalettes.MAT_BEDROCK)
	# Wood splintering block
	gm.fill_box(10, 6, 30, 14, 10, 34, VoxelPalettes.MAT_TIMBER_OAK)
	var m_evs: Array[Dictionary] = []
	var w_res: Dictionary = MaterialResistanceSystemScript.apply_post_impact_behaviors(
		gm, Vector3i(12, 8, 32), gm.cell_to_world_center(Vector3i(12, 8, 32)), Vector3(0, 0, -24),
		VoxelPalettes.MAT_TIMBER_OAK, true, 0, m_evs
	)
	# Reinforced -> Rebar exposure at Tier 0 vs bypass at Tier 2
	gm.fill_box(21, 6, 30, 27, 10, 34, VoxelPalettes.MAT_REINFORCED)
	var rebar_t0: int = 0
	for rx: int in range(22, 27):
		var r0_r: Dictionary = MaterialResistanceSystemScript.apply_post_impact_behaviors(
			gm, Vector3i(rx, 8, 32), gm.cell_to_world_center(Vector3i(rx, 8, 32)), Vector3(0, 0, -24),
			VoxelPalettes.MAT_REINFORCED, true, 0, m_evs
		)
		rebar_t0 += int(r0_r.get("rebar_exposed", 0))
	gm.fill_box(30, 6, 30, 35, 10, 34, VoxelPalettes.MAT_REINFORCED)
	var rebar_t2: int = 0
	for rx2: int in range(31, 35):
		var r2_r: Dictionary = MaterialResistanceSystemScript.apply_post_impact_behaviors(
			gm, Vector3i(rx2, 8, 32), gm.cell_to_world_center(Vector3i(rx2, 8, 32)), Vector3(0, 0, -24),
			VoxelPalettes.MAT_REINFORCED, true, 2, m_evs
		)
		rebar_t2 += int(r2_r.get("rebar_exposed", 0))
	# Steel non-fatal denting
	gm.set_voxel(38, 8, 32, VoxelPalettes.MAT_STEEL_REBAR)
	var st_res: Dictionary = MaterialResistanceSystemScript.apply_post_impact_behaviors(
		gm, Vector3i(38, 8, 32), gm.cell_to_world_center(Vector3i(38, 8, 32)), Vector3(0, 0, -24),
		VoxelPalettes.MAT_STEEL_REBAR, false, 0, m_evs
	)
	# Tier 3 multi-wall overpenetration
	gm.fill_box(42, 6, 20, 48, 12, 36, VoxelPalettes.MAT_BRICK_RED)
	var op_res: Dictionary = MaterialResistanceSystemScript.apply_post_impact_behaviors(
		gm, Vector3i(45, 9, 36), gm.cell_to_world_center(Vector3i(45, 9, 36)), Vector3(0, 0, -30),
		VoxelPalettes.MAT_BRICK_RED, true, 3, m_evs
	)
	var behav_ok: bool = (
		int(w_res.get("splintered", 0)) >= 1
		and rebar_t0 >= 1
		and rebar_t2 == 0
		and bool(st_res.get("steel_dented", false))
		and int(op_res.get("overpen_destroyed", 0)) > 0
	)
	_assert(
		grades_ok and dmg_ok and pen_ok and behav_ok,
		"M21C MaterialResistanceSystem: 8grades=%s dmg=%s pen(0..3)=%s wood=%d rebar(T0/T2)=%d/%d steelDent=%s overpen=%dvox"
		% [str(grades_ok), str(dmg_ok), str(pen_ok), int(w_res.get("splintered", 0)), rebar_t0, rebar_t2, str(st_res.get("steel_dented", false)), int(op_res.get("overpen_destroyed", 0))]
	)

	# 2) DemolitionPhaseSystem: all 6 monotonic phases + SimEventIngestor mount & stage reset
	var dps := DemolitionPhaseSystemScript.new()
	var g_dp := VoxelGrid.new()
	g_dp.set_plot_tier(0)
	StageBuilder.build_incremental_stage(0, 0, 1, g_dp)
	var dp_evs: Array[Dictionary] = []
	var p0: int = dps.evaluate(g_dp, VoxelTypes.GamePhase.PLAYING, false, false, 0, false, dp_evs)
	var p1: int = dps.evaluate(g_dp, VoxelTypes.GamePhase.PLAYING, false, false, 0, true, dp_evs)
	var p2: int = dps.evaluate(g_dp, VoxelTypes.GamePhase.PLAYING, false, false, 60, false, dp_evs)
	var p3: int = dps.evaluate(g_dp, VoxelTypes.GamePhase.PLAYING, true, false, 60, false, dp_evs)
	var p4: int = dps.evaluate(g_dp, VoxelTypes.GamePhase.PLAYING, false, true, 60, false, dp_evs)
	var p5: int = dps.evaluate(g_dp, VoxelTypes.GamePhase.STAGE_CLEAR, false, true, 60, false, dp_evs)
	# Monotonic check: re-evaluating with clean inputs never regresses
	var p_stay: int = dps.evaluate(g_dp, VoxelTypes.GamePhase.PLAYING, false, false, 0, false, dp_evs)
	var sim_dp := GameSim.new()
	sim_dp.load_incremental_stage(0, 0, 1, false)
	sim_dp._ingestor.demo_phases.current_phase = DemolitionPhaseSystemScript.DemoPhase.CRITICAL_FAILURE
	sim_dp.load_incremental_stage(1, 0, 1, false)
	sim_dp.phase = VoxelTypes.GamePhase.PLAYING
	sim_dp.step(DT)
	var ingestor_ok: bool = (sim_dp._ingestor.demo_phases != null and sim_dp._ingestor.demo_phases.current_phase == DemolitionPhaseSystemScript.DemoPhase.BREACH)
	_assert(
		p0 == 0 and p1 == 1 and p2 == 2 and p3 == 3 and p4 == 4 and p5 == 5 and p_stay == 5 and dp_evs.size() == 5 and ingestor_ok,
		"M21C DemolitionPhaseSystem: 6 monotonic phases (0..5), events=%d, ingestorReset=%s" % [dp_evs.size(), str(ingestor_ok)]
	)

	# 3) DistrictCatalog & StageBuilder / StageMetadata (3 Districts x 5 Buildings = 15 + Endless 4+)
	var dlist: Array[Dictionary] = DistrictCatalogScript.get_district_list()
	var seen_b: Dictionary = {}
	var finales_ok: bool = true
	for si: int in range(15):
		var info: Dictionary = DistrictCatalogScript.get_stage_info(si)
		seen_b[str(info.get("building_name", ""))] = true
		var exp_fin: bool = ((si + 1) % 5 == 0)
		if bool(info.get("is_district_finale", false)) != exp_fin:
			finales_ok = false
	var endless_info: Dictionary = DistrictCatalogScript.get_stage_info(15)
	var g_dist := VoxelGrid.new()
	g_dist.set_plot_tier(0)
	var meta_d: VoxelTypes.StageMetadata = StageBuilder.build_incremental_stage(0, 0, 1, g_dist)
	var dist_ok: bool = (
		dlist.size() == 3
		and seen_b.size() == 15
		and finales_ok
		and int(endless_info.get("district_num", 0)) == 4
		and not meta_d.district_id.is_empty()
		and not meta_d.district_name.is_empty()
		and not meta_d.district_building_name.is_empty()
		and not meta_d.district_mechanic.is_empty()
		and CurrencyLedgerScript.IDS.size() == 5
	)
	_assert(
		dist_ok,
		"M21C DistrictCatalog & StageMetadata: 3 districts, %d/15 unique buildings, endlessD%d, stg0='%s — %s'"
		% [seen_b.size(), int(endless_info.get("district_num", 0)), meta_d.district_name, meta_d.district_building_name]
	)


# ==============================================================================
# 26m. Milestone 22 — Heart & Soul: Crew Roster, Daily Slugger, 7 Legendaries & Ascension History
# ==============================================================================
func _test_milestone22_heart_and_soul_roster_newspaper_and_legendaries() -> void:
	print("--- Milestone 22: Crew Roster, The Daily Slugger, 7 Handcrafted Legendaries & Ascension History ---")

	# 1) CrewRosterSystem: "Hank" first recruit, promotion + celebration events, 3-favorite cap & Ascension veteran carry-over
	var roster := CrewRosterSystemScript.new()
	var hank: Dictionary = roster.ensure_recruited(VoxelTypes.CrewUnitId.ROOKIE_BATTER, 1)
	var hank_id: String = str(hank.get("id", ""))
	var hank_name: String = str(hank.get("name", ""))
	var crew_evs: Array[Dictionary] = []
	roster.record_contribution(VoxelTypes.CrewUnitId.ROOKIE_BATTER, 4000, 120, crew_evs)
	var saw_promo: bool = false
	var saw_celeb: bool = false
	for ev: Dictionary in crew_evs:
		var et: String = str(ev.get("type", ""))
		if et == "crew_promoted":
			saw_promo = true
		elif et == "crew_celebrate":
			saw_celeb = true
	var e2: Dictionary = roster.ensure_recruited(VoxelTypes.CrewUnitId.PITCHING_CANNON, 1)
	var e3: Dictionary = roster.ensure_recruited(VoxelTypes.CrewUnitId.MAGNET_DRONE, 1)
	var e4: Dictionary = roster.ensure_recruited(VoxelTypes.CrewUnitId.PRO_SLUGGER, 1)
	var f1: bool = roster.toggle_favorite(hank_id)
	var f2: bool = roster.toggle_favorite(str(e2.get("id", "")))
	var f3: bool = roster.toggle_favorite(str(e3.get("id", "")))
	var f4_cap: bool = roster.toggle_favorite(str(e4.get("id", "")))
	var fav_cnt_before: int = roster.get_favorites().size()
	var carried: Array[Dictionary] = roster.on_ascension_reset()
	var hank_after_asc: Dictionary = {}
	for emp: Dictionary in roster.get_roster():
		if str(emp.get("id", "")) == hank_id:
			hank_after_asc = emp
			break
	var hank_served: int = int(hank_after_asc.get("ascensions_served", 0))
	_assert(
		hank_name == "Hank" and saw_promo and saw_celeb
		and f1 and f2 and f3 and not f4_cap and fav_cnt_before == 3
		and carried.size() == 3 and hank_served == 1,
		"M22 CrewRosterSystem: first='%s', promo=%s, celeb=%s, favCap=%d (4th=%s), ascCarried=%d, HankServed=%d"
		% [hank_name, str(saw_promo), str(saw_celeb), fav_cnt_before, str(f4_cap), carried.size(), hank_served]
	)

	# 2) DailySluggerGenerator: masthead, dynamic headline, bullets mentioning Hank promotion & kicker
	var paper_roster := CrewRosterSystemScript.new()
	paper_roster.ensure_recruited(VoxelTypes.CrewUnitId.ROOKIE_BATTER, 1)
	var breakdown: Dictionary = {
		"stages_cleared": 3,
		"voxels_destroyed": 4000,
		"buildings_leveled": 3,
		"largest_collapse": 180,
		"crew_scrap": 18000.0,
		"cannon_scrap": 9000.0,
		"drone_scrap": 3000.0,
		"total_scrap": 30000.0,
		"summary_line": "3 stages cleared · 30.0K Scrap",
	}
	var paper: Dictionary = DailySluggerGeneratorScript.generate_edition(7200.0, 30000.0, breakdown, paper_roster)
	var masthead: String = str(paper.get("masthead", ""))
	var headline: String = str(paper.get("headline", ""))
	var kicker: String = str(paper.get("kicker", ""))
	var bullets_v: Variant = paper.get("bullets", [])
	var bullets: Array = bullets_v if bullets_v is Array else []
	var mentions_hank: bool = headline.to_lower().find("hank") >= 0 or kicker.to_lower().find("hank") >= 0
	for b: Variant in bullets:
		if str(b).to_lower().find("hank") >= 0:
			mentions_hank = true
	_assert(
		masthead == "THE DAILY SLUGGER" and not headline.is_empty() and bullets.size() >= 2
		and not kicker.is_empty() and mentions_hank,
		"M22 DailySluggerGenerator: masthead='%s', bullets=%d, hankMentioned=%s, headline='%s'"
		% [masthead, bullets.size(), str(mentions_hank), headline]
	)

	# 3) All 7 Handcrafted Legendaries (pure mechanics + milestone unlocks) + MetaProgressionState ascension history + 5-currency lock
	var sim_leg := GameSim.new()
	sim_leg.load_incremental_stage(0, 0, 1, false)
	var econ := sim_leg.economy
	# 3a) The Splinter: cascading wood fracture (<=12 adjacent wood cells)
	var g_sp := VoxelGrid.new()
	g_sp.set_plot_tier(0)
	g_sp.clear()
	g_sp.fill_box(0, 0, 0, g_sp.width - 1, 0, g_sp.depth - 1, VoxelPalettes.MAT_BEDROCK)
	g_sp.fill_box(16, 1, 16, 22, 3, 18, VoxelPalettes.MAT_TIMBER_OAK)
	var sp_evs: Array[Dictionary] = []
	var sp_cnt: int = EquipmentEffectSystemScript.trigger_splinter_cascade(
		g_sp, Vector3i(19, 2, 17), g_sp.cell_to_world_center(Vector3i(19, 2, 17)), sp_evs
	)
	var splinter_ok: bool = (sp_cnt > 0 and sp_cnt <= EquipmentEffectSystemScript.SPLINTER_MAX_CELLS and sp_evs.size() == 1 and str(sp_evs[0].get("type", "")) == "legendary_splinter")

	# 3b) The Bell Ringer: r=4.5 circular structural shockwave
	sim_leg.grid.clear()
	sim_leg.grid.fill_box(0, 0, 0, sim_leg.grid.width - 1, 0, sim_leg.grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	sim_leg.grid.fill_box(18, 1, 20, 28, 8, 28, VoxelPalettes.MAT_BRICK_RED)
	var br_evs: Array[Dictionary] = []
	var equip_fx := EquipmentEffectSystemScript.new()
	var br_cnt: int = equip_fx.trigger_bell_ringer(sim_leg, sim_leg.grid.cell_to_world_center(Vector3i(23, 4, 24)), br_evs)
	var bell_ok: bool = (br_cnt > 0 and br_evs.size() == 1 and str(br_evs[0].get("type", "")) == "legendary_bell_ringer")

	# 3c) The Accountant (+12% per log10 unspent scrap), The Showman (combo/fever/frenzy scale), The Underdog (1-ball +65% dmg / +40% scrap)
	econ.grant_equipment("eq_helmet_accountant")
	econ.equip_item("eq_helmet_accountant")
	econ.scrap = 1000000.0
	var acc_mult: float = EquipmentEffectSystemScript.compute_accountant_dmg_mult(econ)
	econ.grant_equipment("eq_pack_showman")
	econ.equip_item("eq_pack_showman")
	econ.rally_fever = 4.0
	var show_mult: float = EquipmentEffectSystemScript.compute_showman_dmg_mult(econ, 25)
	econ.grant_equipment("eq_pack_underdog")
	econ.equip_item("eq_pack_underdog")
	var ud_one: Dictionary = EquipmentEffectSystemScript.compute_underdog_bonuses(econ, 1)
	var ud_two: Dictionary = EquipmentEffectSystemScript.compute_underdog_bonuses(econ, 2)

	# 3d) The Demolition Derby (oversized_every_5th) & The Wrecking Ball (heavy_slow_penetration) catalog + milestone unlock sweep
	var dd_item: Dictionary = EquipmentSystemScript.get_item("eq_gloves_demo_derby")
	var wb_item: Dictionary = EquipmentSystemScript.get_item("eq_boots_wrecking_ball")
	econ.highest_stage_cleared = 9
	econ.lifetime_scrap = 2500000.0
	econ.total_ascensions = 1
	econ.highest_post_asc_stage = 4
	var unlock_evs: Array[Dictionary] = []
	var newly_unlocked: Array[String] = EquipmentEffectSystemScript.check_milestone_legendary_unlocks(econ, unlock_evs)
	var all_7_owned: bool = true
	for lid: String in [
		"eq_bat_splinter", "eq_bat_bell_ringer", "eq_gloves_demo_derby",
		"eq_helmet_accountant", "eq_boots_wrecking_ball", "eq_pack_showman", "eq_pack_underdog",
	]:
		if not econ.meta.equipment_owned.has(lid):
			all_7_owned = false

	# 3e) MetaProgressionState ascension history & comparison + 5-currency lock
	econ.meta.record_ascension_run({
		"asc_num": 1,
		"clear_sec": 360.0,
		"buildings": 4,
		"max_collapse": 420,
		"peak_sps": 18000.0,
		"voxels": 12000,
	})
	var comp: Dictionary = econ.meta.get_ascension_comparison({
		"asc_num": 2,
		"clear_sec": 310.0,
		"buildings": 7,
		"max_collapse": 680,
		"peak_sps": 45000.0,
		"voxels": 24000,
	})
	var prev_run: Dictionary = comp.get("previous", {})
	var cur_run: Dictionary = comp.get("current", {})
	var bldg_delta: int = int(cur_run.get("buildings", 0)) - int(prev_run.get("buildings", 0))
	var hist_ok: bool = (
		econ.meta.ascension_history.size() == 1
		and bool(comp.get("has_previous", false))
		and bldg_delta == 3
		and CurrencyLedgerScript.IDS.size() == 5
	)
	_assert(
		splinter_ok and bell_ok
		and acc_mult >= 1.70 and show_mult >= 1.30
		and float(ud_one.get("dmg_mult", 1.0)) >= 1.64 and float(ud_one.get("scrap_mult", 1.0)) >= 1.39
		and float(ud_two.get("dmg_mult", 0.0)) == 1.0
		and str(dd_item.get("effect", "")) == "oversized_every_5th"
		and str(wb_item.get("effect", "")) == "heavy_slow_penetration"
		and all_7_owned and not newly_unlocked.is_empty() and hist_ok,
		"M22 7 Handcrafted Legendaries & Ascension History: splinter=%d, bell=%d, acc=%.2fx, show=%.2fx, ud=%.2fx/%.2fx, all7=%s, bldgDelta=%d"
		% [sp_cnt, br_cnt, acc_mult, show_mult, float(ud_one.get("dmg_mult", 1.0)), float(ud_one.get("scrap_mult", 1.0)), str(all_7_owned), bldg_delta]
	)


# ==============================================================================
# 26n. Milestone 23 — Release 23A: ManagerModeController (Relaxed Auto-Play & Speed Preservation)
# ==============================================================================
func _test_milestone24_career() -> void:
	var sim := GameSim.new()
	sim.start_new_run()
	var mgr := ManagerModeControllerScript.new()
	mgr.toggle_mode()
	mgr.step_manager_auto_play(sim, DT)
	var rookie := mgr.get_snapshot()
	sim.launch_serve()
	sim.ball.is_split_echo = true
	sim.ball.echo_life = DT * 0.5
	sim.step(DT)
	_assert(sim.phase == VoxelTypes.GamePhase.SERVE and sim.active_ball_count == 0,
		"M24 Expiry of the final temporary ball restores Serve")
	var grid := sim.grid
	var outside := grid.origin - Vector3(0, 0, 20)
	var miss := grid.carve_crater(outside, 2.5, 44.0, VoxelTypes.Element.FIRE, 29)
	_assert(miss.get("destroyed_count", -1) == 0, "M24 Tunneler past the rear boundary is harmless")
	var crater := grid.carve_crater(grid.origin, 2.5, 44.0, VoxelTypes.Element.NONE, 0xffffffff)
	_assert(crater.has("destroyed_count"), "M24 Unsigned reward seeds fit the crater kernel")
	sim.economy.total_ascensions = 4
	mgr.step_manager_auto_play(sim, DT)
	var veteran := mgr.get_snapshot()
	_assert(rookie.accuracy < veteran.accuracy and rookie.power < veteran.power
		and rookie.serve_interval > veteran.serve_interval and sim.pacing.radius_scale(sim) == 1.0,
		"M24 Veteran Manager gains accuracy, power, faster serves and full impacts")


func _test_milestone23a_manager_mode_controller() -> void:
	print("--- Milestone 23A: ManagerModeController (Slugger <-> Manager & 2.0x Speed Preservation) ---")
	var mgr := ManagerModeControllerScript.new()
	var init_ok: bool = (not mgr.is_manager_mode() and mgr.get_mode_name() == "SLUGGER")
	mgr.toggle_mode()
	var entered_ok: bool = (mgr.is_manager_mode() and mgr.get_mode_name() == "MANAGER")

	var sim_m := GameSim.new()
	sim_m.load_incremental_stage(0, 0, 1, false)
	sim_m.economy.total_ascensions = 3
	sim_m.economy.recompute_stats()
	sim_m.speed_ctrl.set_speed(sim_m.economy, 2.0)

	var min_eff_scale: float = 99.0
	for _tick: int in range(720):
		var mres: Dictionary = mgr.step_manager_auto_play(sim_m, DT)
		var eff_s: float = sim_m.speed_ctrl.get_effective_scale(sim_m, DT)
		if eff_s < min_eff_scale:
			min_eff_scale = eff_s
		sim_m.step(DT)
		if bool(mres.get("swung", false)) and sim_m.stage_voxels_destroyed > 0:
			break

	var snap: Dictionary = mgr.get_snapshot()
	mgr.reset()
	var reset_ok: bool = (
		not mgr.is_manager_mode()
		and mgr.get_mode_name() == "SLUGGER"
		and mgr.auto_serves == 0
		and mgr.auto_swings == 0
	)
	_assert(
		init_ok and entered_ok
		and int(snap.get("auto_serves", 0)) >= 1
		and sim_m.stage_voxels_destroyed > 0
		and is_equal_approx(min_eff_scale, 2.0)
		and reset_ok
		and CurrencyLedgerScript.IDS.size() == 5,
		"M23A ManagerModeController: serves=%d swings=%d voxels=%d minSpeed=%.2fx reset=%s currencies=%d"
		% [int(snap.get("auto_serves", 0)), int(snap.get("auto_swings", 0)), sim_m.stage_voxels_destroyed, min_eff_scale, str(reset_ok), CurrencyLedgerScript.IDS.size()]
	)


# ==============================================================================
# 26o. Milestone 23 — Release 23C: Siege Lifespan, Core Vaults & No 1.01s Core Pop
# ==============================================================================
func _test_milestone23c_siege_lifespan_and_core_protection() -> void:
	print("--- Milestone 23C: Siege Lifespan, Core Vaults & Stage 0 10s Core Protection ---")
	var curves_ok: bool = (
		BalanceConfigScript.STAGE_HP_CURVE.size() >= 5
		and BalanceConfigScript.STAGE_HP_CURVE[0] >= 4.5
		and BalanceConfigScript.CORE_SIEGE_HP_CURVE.size() >= 5
		and BalanceConfigScript.CORE_SIEGE_HP_CURVE[0] >= 18
	)

	var g_s0 := VoxelGrid.new()
	StageBuilder.build_incremental_stage(0, 0, 1, g_s0)
	var struct_hp: int = 0
	var min_core_hp: int = 999999
	var max_glass_hp: int = 0
	var core_cnt: int = 0
	var glass_cnt: int = 0
	for i: int in range(g_s0.materials.size()):
		var mid: int = g_s0.materials[i]
		if mid == 0 or (g_s0.flags[i] & VoxelGrid.FLAG_TERRAIN) != 0:
			continue
		var h: int = int(g_s0.hp[i])
		struct_hp += h
		if VoxelPalettes.get_kind(mid) == VoxelTypes.BrickKind.CORE:
			core_cnt += 1
			if h < min_core_hp:
				min_core_hp = h
		if mid == VoxelPalettes.MAT_GLASS:
			glass_cnt += 1
			if h > max_glass_hp:
				max_glass_hp = h

	# Live 120Hz Stage 0 Precision targeting for 10.0s: first break <= 4.0s, 0 cores popped through 10.0s
	var sim_s0 := GameSim.new()
	sim_s0.load_incremental_stage(0, 0, 1, false)
	var tot_cores: int = sim_s0.grid.total_cores
	var cores_w: Array[Vector3] = sim_s0.grid.get_core_world_positions()
	var target_core: Vector3 = Vector3(0.0, 6.0, -10.0)
	var best_z: float = -999.0
	for cw: Vector3 in cores_w:
		if cw.z > best_z:
			best_z = cw.z
			target_core = cw
	var t_first_break: float = -1.0
	var swing_cd: float = 0.0
	for tick: int in range(1200):
		var t_sec: float = float(tick) * DT
		swing_cd = maxf(0.0, swing_cd - DT)
		var p_pos: Vector3 = sim_s0.player.state.pos
		var to_c: Vector3 = target_core - (p_pos + Vector3(0.0, 1.35, 0.0))
		var yaw: float = atan2(-to_c.x, maxf(0.5, -to_c.z))
		var pitch: float = clampf(atan2(to_c.y, maxf(0.5, Vector2(to_c.x, to_c.z).length())), -0.35, 0.45)
		sim_s0.set_aim(yaw, pitch, target_core)
		if sim_s0.phase == VoxelTypes.GamePhase.SERVE:
			sim_s0.launch_serve()
		elif sim_s0.phase == VoxelTypes.GamePhase.PLAYING:
			var b0: VoxelTypes.BallState = sim_s0.ball
			if b0 != null and b0.active and b0.vel.z > 0.5:
				var dx: float = sim_s0.projected_intercept.x - p_pos.x
				sim_s0.set_move_input(Vector2(clampf(dx * 2.0, -1.0, 1.0), 0.0))
				if sim_s0.time_to_impact >= 0.0 and sim_s0.time_to_impact <= 0.10 and swing_cd <= 0.0:
					sim_s0.trigger_swing()
					swing_cd = 0.28
			else:
				sim_s0.set_move_input(Vector2.ZERO)
		sim_s0.step(DT)
		if t_first_break < 0.0 and sim_s0.stage_voxels_destroyed > 0:
			t_first_break = t_sec
	var cores_intact_10s: bool = (tot_cores > 0 and sim_s0.grid.remaining_cores == tot_cores)
	_assert(
		curves_ok
		and struct_hp >= 100000 and core_cnt >= 6 and min_core_hp >= 18
		and glass_cnt > 0 and max_glass_hp == 1
		and t_first_break >= 0.0 and t_first_break <= 4.0
		and cores_intact_10s,
		"M23C Siege Lifespan & Core Vaults: structHP=%d coreHP=%d glassHP=%d tFirstBreak=%.2fs cores@10s=%d/%d"
		% [struct_hp, min_core_hp, max_glass_hp, t_first_break, sim_s0.grid.remaining_cores, tot_cores]
	)


# ==============================================================================
# 26p. Milestone 23 — Release 23D: SalvageSystem (4 Tiers, Rubble Clustering & Additive Recovery)
# ==============================================================================
func _test_milestone23d_salvage_workers_and_recovery_loop() -> void:
	print("--- Milestone 23D: SalvageSystem (Visible Salvage Workers, 4 Tiers & Additive Scrap) ---")
	var sim_sv := GameSim.new()
	sim_sv.load_incremental_stage(0, 0, 1, false)
	sim_sv.launch_serve()
	sim_sv.step(DT)
	var sv: SalvageSystemScript = sim_sv.workers.salvage
	var init_workers: int = sv.active_workers

	# 1) Rubble spawning & 2.2u clustering from brick_break + collapse events
	sv.ingest_destruction_event({"type": "brick_break", "pos": Vector3(-8.0, 2.5, -2.0), "kind": VoxelTypes.BrickKind.STANDARD})
	sv.ingest_destruction_event({"type": "brick_break", "pos": Vector3(-7.4, 2.0, -1.6), "kind": VoxelTypes.BrickKind.ARMORED})
	sv.ingest_destruction_event({"type": "collapse", "pos": Vector3(6.0, 4.0, -3.0), "count": 40})
	var snap_after_drop: Dictionary = sv.get_snapshot()
	var rubble_clustered_ok: bool = (int(snap_after_drop.get("active_rubble", 0)) == 2)

	# 2) All 4 equipment tiers (0..3) & worker scaling (1..8) driven by real EconomyState upgrades
	var t0: int = sv.equip_tier
	sim_sv.economy.levels["upg_scrap_magnet"] = 1
	sim_sv.economy.recompute_stats()
	sim_sv.step(DT)
	var t1: int = sv.equip_tier
	sim_sv.economy.levels["crew_magnet_drone"] = 1
	sim_sv.economy.recompute_stats()
	sim_sv.step(DT)
	var t2: int = sv.equip_tier
	var conv_t2: bool = sv.conveyor_active
	sim_sv.economy.levels["crew_magnet_drone"] = 3
	sim_sv.economy.levels["crew_rookie_batter"] = 6
	sim_sv.economy.levels["upg_scrap_magnet"] = 3
	sim_sv.economy.recompute_stats()
	sim_sv.step(DT)
	var t3: int = sv.equip_tier
	var max_w: int = sv.active_workers

	# 3) Full haul-to-Dugout cycle emits salvage_delivered & credits additive Scrap
	var scrap_before: float = sim_sv.economy.scrap
	var saw_delivered: bool = false
	for _tk: int in range(600):
		var evs: Array[Dictionary] = sim_sv.step(DT)
		for ev: Dictionary in evs:
			if str(ev.get("type", "")) == "salvage_delivered" and float(ev.get("scrap", 0.0)) > 0.0:
				saw_delivered = true
		if saw_delivered:
			break
	var scrap_after: float = sim_sv.economy.scrap
	var chunks_hauled: int = sv.total_chunks_hauled
	var scrap_salvaged: float = sv.total_scrap_salvaged

	# 4) reset_stage() clears active rubble cleanly
	sv.reset_stage()
	var snap_reset: Dictionary = sv.get_snapshot()
	_assert(
		init_workers >= 1 and rubble_clustered_ok
		and t0 == 0 and t1 == 1 and t2 == 2 and conv_t2 and t3 == 3 and max_w == 8
		and saw_delivered and scrap_after > scrap_before and chunks_hauled > 0 and scrap_salvaged > 0.0
		and int(snap_reset.get("active_rubble", -1)) == 0
		and CurrencyLedgerScript.IDS.size() == 5 and EconomyCatalogScript.get_all_entries().size() == 64,
		"M23D SalvageSystem: initW=%d cluster=%s tiers=%d/%d/%d/%d conv=%s maxW=%d deliv=%s hauled=%d scrap=+%.1f resetRubble=%d"
		% [init_workers, str(rubble_clustered_ok), t0, t1, t2, t3, str(conv_t2), max_w, str(saw_delivered), chunks_hauled, scrap_salvaged, int(snap_reset.get("active_rubble", -1))]
	)


# ==============================================================================
# 26q. Milestone 25 — Release 25A (The Slow Burn): Tempo Parity, Granular Scaling & Cadence
# ==============================================================================
func _test_milestone25a_slow_burn_physics_and_cadence() -> void:
	print("--- Milestone 25A: The Slow Burn (-25% Tempo Parity, Granular CareerPacing & Slower Cadence) ---")

	# 1) All 3 Tempo presets synced 1:1 between BalanceConfig.TEMPO_PRESETS and VoxelTypes.TempoConfig.for_preset()
	var tempo_sync_ok: bool = true
	var exp_out: Dictionary = {
		VoxelTypes.TempoPreset.FAST: 18.6,
		VoxelTypes.TempoPreset.BALANCED: 14.8,
		VoxelTypes.TempoPreset.DELIBERATE: 12.4,
	}
	for preset_id: int in exp_out.keys():
		var cfg_d: Dictionary = BalanceConfigScript.TEMPO_PRESETS[preset_id]
		var tc: VoxelTypes.TempoConfig = VoxelTypes.TempoConfig.for_preset(preset_id)
		if (
			not is_equal_approx(float(cfg_d["outbound_base_speed"]), float(exp_out[preset_id]))
			or not is_equal_approx(tc.outbound_base_speed, float(cfg_d["outbound_base_speed"]))
			or not is_equal_approx(tc.outbound_max_speed, float(cfg_d["outbound_max_speed"]))
			or not is_equal_approx(tc.return_speed_min, float(cfg_d["return_speed_min"]))
			or not is_equal_approx(tc.return_speed_max, float(cfg_d["return_speed_max"]))
			or not is_equal_approx(tc.return_gravity, float(cfg_d["return_gravity"]))
			or not is_equal_approx(tc.bunt_speed, float(cfg_d["bunt_speed"]))
		):
			tempo_sync_ok = false
	_assert(
		tempo_sync_ok
		and is_equal_approx(BalanceConfigScript.RETURN_SPEED_MIN, 8.8)
		and is_equal_approx(BalanceConfigScript.RETURN_SPEED_MAX, 12.2),
		"M25A Tempo Parity (FAST=18.6 / BALANCED=14.8 / DELIBERATE=12.4 & Return 8.8..12.2): synced=%s" % str(tempo_sync_ok)
	)

	# 2) CareerPacing.radius_scale() granular start (<=0.20), upgrade growth, and instant 1.0 after Ascension
	var sim_cp := GameSim.new()
	sim_cp.load_incremental_stage(0, 0, 1, false)
	var cp := CareerPacingScript.new()
	var r_fresh: float = cp.radius_scale(sim_cp)
	sim_cp.economy.levels["upg_crater_radius"] = 2
	sim_cp.economy.levels["upg_ball_dmg"] = 3
	sim_cp.economy.levels["upg_charge_swing"] = 2
	var r_upg: float = cp.radius_scale(sim_cp)
	sim_cp.economy.total_ascensions = 1
	var r_asc: float = cp.radius_scale(sim_cp)
	_assert(
		r_fresh <= 0.20 and r_upg >= 0.30 and r_upg > r_fresh and is_equal_approx(r_asc, 1.0),
		"M25A+M27B CareerPacing Granular Scaling: fresh=%.2f -> upgraded=%.2f -> ascended=%.2f" % [r_fresh, r_upg, r_asc]
	)

	# 3) Slower automated pitch cadence (WorkerSim cannons & loaner + ManagerModeController serve/swing)
	var econ_c := EconomyStateScript.new()
	var ws_c := WorkerSimScript.new()
	econ_c.levels["crew_pitching_cannon"] = 1
	econ_c.recompute_stats()
	var cad_1: float = ws_c.get_cannon_cadence(econ_c, 1.0)
	econ_c.levels["crew_pitching_cannon"] = 12
	econ_c.levels["upg_worker_speed"] = 8
	econ_c.levels["syn_twin_cannons"] = 1
	econ_c.recompute_stats()
	var cad_heavy: float = ws_c.get_cannon_cadence(econ_c, 1.0)
	var mgr_c := ManagerModeControllerScript.new()
	var mgr_snap: Dictionary = mgr_c.get_snapshot()
	var mgr_serve_0: float = float(mgr_snap.get("serve_interval", 0.0))
	_assert(
		cad_1 >= 3.0 and cad_heavy <= 1.2 and cad_heavy < cad_1
		and WorkerSimScript.LOANER_FIRE_INTERVAL >= 4.0
		and mgr_serve_0 >= 5.0 and ManagerModeControllerScript.AUTO_SWING_COOLDOWN_SEC >= 0.60,
		"M25A Slow Automated Cadence: cannon1=%.2fs heavy=%.2fs loaner=%.2fs mgrServe=%.2fs mgrSwingCd=%.2fs"
		% [cad_1, cad_heavy, WorkerSimScript.LOANER_FIRE_INTERVAL, mgr_serve_0, ManagerModeControllerScript.AUTO_SWING_COOLDOWN_SEC]
	)


# ==============================================================================
# 26r. Milestone 25 — Release 25B: 5 Building Sub-Milestones Per Building
# ==============================================================================
func _test_milestone25b_building_sub_milestones() -> void:
	print("--- Milestone 25B: BuildingMilestoneSystem (5 Sub-Milestones, Additive Scrap & Temp-Mode Guard) ---")
	var bms := BuildingMilestoneSystemScript.new()
	var econ_b := EconomyStateScript.new()
	var g_b := VoxelGrid.new()
	g_b.set_plot_tier(0)
	StageBuilder.build_incremental_stage(0, 0, 1, g_b)
	var b_evs: Array[Dictionary] = []

	# 1) All 5 milestones trigger strictly once with additive stage-scaled Scrap via "milestones"
	var scrap0: float = econ_b.scrap
	# Carve >100 building voxels to trigger breach_exterior (index 0)
	g_b.carve_crater(g_b.cell_to_world_center(Vector3i(32, 8, 42)), 5.0, 40.0, VoxelTypes.Element.NONE, 2501)
	bms.evaluate(g_b, VoxelTypes.GamePhase.PLAYING, false, 0, false, b_evs, econ_b, 1, false)
	bms.evaluate(g_b, VoxelTypes.GamePhase.PLAYING, false, 14, false, b_evs, econ_b, 1, false)
	bms.evaluate(g_b, VoxelTypes.GamePhase.PLAYING, false, 14, true, b_evs, econ_b, 1, false)
	bms.evaluate(g_b, VoxelTypes.GamePhase.PLAYING, false, 36, true, b_evs, econ_b, 1, false)
	bms.evaluate(g_b, VoxelTypes.GamePhase.STAGE_CLEAR, true, 36, true, b_evs, econ_b, 1, false)
	# Re-evaluating after all 5 are done must emit 0 duplicate events
	var ev_cnt_before_dup: int = b_evs.size()
	bms.evaluate(g_b, VoxelTypes.GamePhase.STAGE_CLEAR, true, 60, true, b_evs, econ_b, 1, false)
	var no_dups_ok: bool = (b_evs.size() == ev_cnt_before_dup and ev_cnt_before_dup == 5)
	var ids_ok: bool = true
	var rewards_ok: bool = true
	for k: int in range(mini(5, b_evs.size())):
		if str(b_evs[k].get("type", "")) != "building_milestone_reached" or str(b_evs[k].get("id", "")) != BuildingMilestoneSystemScript.IDS[k]:
			ids_ok = false
		if float(b_evs[k].get("reward_scrap", 0.0)) <= 0.0 or int(b_evs[k].get("completed_count", 0)) != k + 1:
			rewards_ok = false
	var scrap_gained: float = econ_b.scrap - scrap0

	# 2) Temporary mode guard: 0.0 Career Scrap credited when is_temp_mode == true
	bms.reset()
	var snap_reset: Dictionary = bms.get_snapshot()
	var scrap_before_temp: float = econ_b.scrap
	var temp_evs: Array[Dictionary] = []
	bms.evaluate(g_b, VoxelTypes.GamePhase.STAGE_CLEAR, true, 40, true, temp_evs, econ_b, 1, true)
	var temp_zero_scrap: bool = is_equal_approx(econ_b.scrap, scrap_before_temp) and temp_evs.size() == 5 and is_equal_approx(float(temp_evs[0].get("reward_scrap", -1.0)), 0.0)

	# 3) Reset on stage change in live GameSim (via DemolitionPhaseSystem.milestones)
	var sim_b := GameSim.new()
	sim_b.load_incremental_stage(0, 0, 1, false)
	sim_b._ingestor.demo_phases.milestones.completed_mask = 0b00111
	sim_b.load_incremental_stage(1, 0, 1, false)
	sim_b.phase = VoxelTypes.GamePhase.PLAYING
	sim_b.step(DT)
	var sim_reset_ok: bool = (sim_b._ingestor.demo_phases.milestones.completed_mask == 0)
	_assert(
		no_dups_ok and ids_ok and rewards_ok and scrap_gained > 0.0
		and int(snap_reset.get("completed_count", -1)) == 0
		and temp_zero_scrap and sim_reset_ok
		and CurrencyLedgerScript.IDS.size() == 5 and EconomyCatalogScript.get_all_entries().size() == 64,
		"M25B BuildingMilestoneSystem: 5/5 once=%s ids=%s rewards=%s scrap=+%.1f tempZero=%s simReset=%s"
		% [str(no_dups_ok), str(ids_ok), str(rewards_ok), scrap_gained, str(temp_zero_scrap), str(sim_reset_ok)]
	)


# ==============================================================================
# 26s. Milestone 25 — Release 25D: Live 120Hz Slow Burn End-to-End Integration
# ==============================================================================
func _test_milestone25d_slow_burn_e2e_integration() -> void:
	print("--- Milestone 25D: Live 120Hz Slow Burn End-to-End Integration ---")
	var sim_e2e := GameSim.new()
	sim_e2e.start_new_run()
	var mgr_e2e := ManagerModeControllerScript.new()
	mgr_e2e.toggle_mode()

	var saw_ms_ev: bool = false
	var ms_ev_scrap: float = 0.0
	for _tk: int in range(3600):
		mgr_e2e.step_manager_auto_play(sim_e2e, DT)
		var evs: Array[Dictionary] = sim_e2e.step(DT)
		for ev: Dictionary in evs:
			if str(ev.get("type", "")) == "building_milestone_reached":
				saw_ms_ev = true
				ms_ev_scrap += float(ev.get("reward_scrap", 0.0))
		if saw_ms_ev:
			break

	var ms_live_cnt: int = sim_e2e._ingestor.demo_phases.milestones.get_completed_count()
	var ledger_ms_scrap: float = float(sim_e2e.economy.ledger.get_account("scrap").source_breakdown.get("milestones", 0.0))
	sim_e2e.next_stage()
	sim_e2e.phase = VoxelTypes.GamePhase.PLAYING
	sim_e2e.step(DT)
	var ms_after_next: int = sim_e2e._ingestor.demo_phases.milestones.get_completed_count()
	_assert(
		saw_ms_ev and ms_live_cnt >= 1 and ms_ev_scrap > 0.0 and ledger_ms_scrap > 0.0
		and ms_after_next == 0
		and is_equal_approx(BalanceConfigScript.ASCENSION_SCRAP_BASE, 100_000_000.0)
		and EconomyCatalogScript.get_all_entries().size() == 64
		and CurrencyLedgerScript.IDS.size() == 5,
		"M25D Live 120Hz Slow Burn E2E: milestones=%d evScrap=+%.1f ledgerMilestones=+%.1f resetOnNext=%d"
		% [ms_live_cnt, ms_ev_scrap, ledger_ms_scrap, ms_after_next]
	)


# ==============================================================================
# 26t. Milestone 26 — Release 26A: The Training Grounds Facility & 3-Activity Sim
# ==============================================================================
func _test_milestone26a_training_grounds_facility_and_activities() -> void:
	print("--- Milestone 26A: The Training Grounds (Voxel Facility, Batting Practice, Home Run Derby & Lab) ---")

	# 1) Dedicated Voxel Baseball Facility (BP & Derby on Tier 0 64x48x80)
	var g_bp := VoxelGrid.new()
	StageBuilder.build_training_grounds_stage(g_bp, false, 2601)
	var g_db := VoxelGrid.new()
	StageBuilder.build_training_grounds_stage(g_db, true, 2601)
	var bp_struct: int = 0
	var bp_max_hp: int = 0
	var bp_glass_hp: int = 0
	var bp_infield_obstr: int = 0
	for z: int in range(g_bp.depth):
		for y: int in range(g_bp.height):
			for x: int in range(g_bp.width):
				var i: int = g_bp.idx(x, y, z)
				var mid: int = g_bp.materials[i]
				if mid == 0 or (g_bp.flags[i] & VoxelGrid.FLAG_TERRAIN) != 0:
					continue
				if x >= 4 and x <= 59 and z >= 62 and y >= 4:
					bp_infield_obstr += 1
				var kind: int = VoxelPalettes.get_kind(mid)
				if kind != VoxelTypes.BrickKind.CORE:
					bp_struct += 1
					bp_max_hp = maxi(bp_max_hp, int(g_bp.hp[i]))
				if mid == VoxelPalettes.MAT_GLASS:
					bp_glass_hp = maxi(bp_glass_hp, int(g_bp.hp[i]))
	var db_struct: int = 0
	for i: int in range(g_db.materials.size()):
		var mid: int = g_db.materials[i]
		if mid != 0 and (g_db.flags[i] & VoxelGrid.FLAG_TERRAIN) == 0 and VoxelPalettes.get_kind(mid) != VoxelTypes.BrickKind.CORE:
			db_struct += 1
	_assert(
		g_bp.width == 64 and g_bp.height == 48 and g_bp.depth == 80
		and bp_struct >= 8000 and g_bp.total_cores >= 3 and g_db.total_cores >= 3
		and bp_max_hp <= 4 and bp_glass_hp == 1 and bp_infield_obstr == 0
		and db_struct > bp_struct,
		"M26A Training Grounds Facility: bp=%dvox/cores=%d derby=%dvox/cores=%d maxHP=%d glassHP=%d obstr=%d"
		% [bp_struct, g_bp.total_cores, db_struct, g_db.total_cores, bp_max_hp, bp_glass_hp, bp_infield_obstr]
	)

	# 2) Activity 0: Batting Practice (windup -> single pitch -> live swing grade -> no premature STAGE_CLEAR)
	var sim_tg := GameSim.new()
	sim_tg.load_incremental_stage(0, 0, 1, false)
	var mc_tg := GameModeControllerScript.new()
	var enter_bp: Dictionary = mc_tg.enter_batting_cage(sim_tg, 0, BattingCageStateScript.Activity.BATTING_PRACTICE)
	var saw_windup: bool = false
	var swung_bp: bool = false
	for _tk: int in range(600):
		var act_bp := sim_tg.batting_cage.activities
		if act_bp.pitch_windup_t > 0.0:
			saw_windup = true
		if not swung_bp and sim_tg.ball != null and sim_tg.ball.active and sim_tg.ball.vel.z > 0.5 and sim_tg.ball.pos.z >= -1.8:
			sim_tg.set_aim(0.0, 0.22, Vector3(0.0, 6.0, -24.0))
			sim_tg.trigger_swing()
			swung_bp = true
		sim_tg.step(DT)
		if act_bp.bp_hits >= 1 and _tk > 180:
			break
	var bp_snap: Dictionary = sim_tg.batting_cage.get_snapshot()
	var bp_ok: bool = (
		bool(enter_bp.get("ok", false))
		and saw_windup and swung_bp
		and int(bp_snap.get("bp_hits", 0)) >= 1
		and str(bp_snap.get("bp_last_grade", "")) in ["PERFECT", "GREAT", "SOLID", "BUNT"]
		and float(bp_snap.get("bp_last_exit_mph", 0.0)) >= 68.0
		and float(bp_snap.get("bp_last_distance_ft", 0.0)) >= 120.0
		and int(bp_snap.get("bp_best_streak", 0)) >= 1
		and sim_tg.phase != VoxelTypes.GamePhase.STAGE_CLEAR
	)
	_assert(
		bp_ok,
		"M26A Batting Practice: windup=%s hits=%d grade=%s mph=%.1f dist=%.0fft streak=%d"
		% [str(saw_windup), int(bp_snap.get("bp_hits", 0)), str(bp_snap.get("bp_last_grade", "")), float(bp_snap.get("bp_last_exit_mph", 0.0)), float(bp_snap.get("bp_last_distance_ft", 0.0)), int(bp_snap.get("bp_best_streak", 0))]
	)

	# 3) Activity 1: Home Run Derby (full 10-pitch round, scoring, medal event, export & reset)
	sim_tg.batting_cage.set_activity(sim_tg, BattingCageStateScript.Activity.HOME_RUN_DERBY)
	var saw_derby_done: bool = false
	var derby_ev_medal: int = -1
	var swing_cd_d: float = 0.0
	for _tk: int in range(6000):
		swing_cd_d = maxf(0.0, swing_cd_d - DT)
		var act_d := sim_tg.batting_cage.activities
		if act_d.pitch_state == TrainingGroundsActivitiesScript.PitchState.COOLDOWN and not act_d.derby_round_complete:
			sim_tg.batting_cage.request_pitch_now()
		if swing_cd_d <= 0.0 and sim_tg.ball != null and sim_tg.ball.active and sim_tg.ball.vel.z > 0.5 and sim_tg.ball.pos.z >= -1.8:
			sim_tg.set_aim(0.0, 0.24, Vector3(0.0, 7.0, -28.0))
			sim_tg.trigger_swing()
			swing_cd_d = 0.40
		var evs: Array[Dictionary] = sim_tg.step(DT)
		for ev: Dictionary in evs:
			if str(ev.get("type", "")) == "training_derby_complete":
				saw_derby_done = true
				derby_ev_medal = int(ev.get("medal", -1))
		if saw_derby_done:
			break
	var d_act := sim_tg.batting_cage.activities
	var exp_medal: int = TrainingGroundsActivitiesScript.compute_derby_medal(d_act.derby_score)
	var rec_export: Dictionary = sim_tg.batting_cage.export_session_records()
	sim_tg.batting_cage.start_new_derby_round(sim_tg)
	var derby_reset_ok: bool = (d_act.derby_pitch_num == 0 and not d_act.derby_round_complete and d_act.derby_score == 0)

	# 4) Demolition Lab default parity & clean exit back to Career
	var exit_ok: bool = mc_tg.exit_to_career(sim_tg) and mc_tg.is_career_mode()
	var lab_cage := BattingCageStateScript.new()
	var sim_lab := GameSim.new()
	sim_lab.load_incremental_stage(0, 0, 1, false)
	lab_cage.start(sim_lab, 0)
	var lab_default_ok: bool = (lab_cage.activity == BattingCageStateScript.Activity.DEMOLITION_LAB and lab_cage.unlimited_balls)
	_assert(
		saw_derby_done and derby_ev_medal == exp_medal and int(rec_export.get("derby_best_score", 0)) > 0
		and derby_reset_ok and exit_ok and lab_default_ok,
		"M26A Home Run Derby & Lab Parity: done=%s medal=%d(exp=%d) best=%d reset=%s exitCareer=%s labDefault=%s"
		% [str(saw_derby_done), derby_ev_medal, exp_medal, int(rec_export.get("derby_best_score", 0)), str(derby_reset_ok), str(exit_ok), str(lab_default_ok)]
	)


# ==============================================================================
# 26u. Milestone 26 — Release 26B: TrainingMastery Ladder & WeaponSolver Integration
# ==============================================================================
func _test_milestone26b_training_mastery_and_weapon_integration() -> void:
	print("--- Milestone 26B: TrainingMastery (Rank 0..5 Ladder, Zero-Drift Rank 0 & WeaponSolver Hook) ---")
	var tm := TrainingMasteryScript.new()
	var r0_ok: bool = (
		tm.mastery_rank == 0
		and is_equal_approx(tm.get_swing_power_mult(), 1.0)
		and is_equal_approx(tm.get_manual_scrap_mult(), 1.0)
		and is_equal_approx(tm.get_sweet_spot_bonus_sec(), 0.0)
	)
	tm.merge_session_records({"bp_hits": 10})
	var r1_ok: bool = (tm.mastery_rank == 1 and is_equal_approx(tm.get_swing_power_mult(), 1.02) and is_equal_approx(tm.get_sweet_spot_bonus_sec(), 0.002))
	tm.merge_session_records({"bp_hits": 15})
	var r2_ok: bool = (tm.mastery_rank == 2 and is_equal_approx(tm.get_swing_power_mult(), 1.04) and is_equal_approx(tm.get_manual_scrap_mult(), 1.03))
	tm.merge_session_records({"bp_hits": 25, "derby_best_medal": 3, "derby_best_score": 12500})
	var s3: Dictionary = tm.get_rank_summary()
	var r3_ok: bool = (tm.mastery_rank == 3 and bool(s3.get("unlocks_gold_trail", false)) and is_equal_approx(tm.get_swing_power_mult(), 1.06) and is_equal_approx(tm.get_manual_scrap_mult(), 1.05))
	tm.merge_session_records({"bp_hits": 50})
	var r4_ok: bool = (tm.mastery_rank == 4 and is_equal_approx(tm.get_swing_power_mult(), 1.08) and is_equal_approx(tm.get_sweet_spot_bonus_sec(), 0.004))
	tm.merge_session_records({"bp_hits": 100})
	var s5: Dictionary = tm.get_rank_summary()
	var r5_ok: bool = (
		tm.mastery_rank == 5
		and bool(s5.get("hall_of_fame", false))
		and str(s5.get("rank_title", "")) == "HALL OF FAME"
		and is_equal_approx(tm.get_swing_power_mult(), 1.10)
		and is_equal_approx(tm.get_manual_scrap_mult(), 1.08)
		and is_equal_approx(tm.get_sweet_spot_bonus_sec(), 0.005)
	)

	# Live WeaponSolver integration via EquipmentEffectSystem (Rank 0 = 1.0/0.0; Rank 5 = 1.10/0.005)
	var sim_tm := GameSim.new()
	sim_tm.load_incremental_stage(0, 0, 1, false)
	sim_tm.step(DT)
	var ws_r0_ok: bool = (
		is_equal_approx(sim_tm.weapon_solver._training_power_mult, 1.0)
		and is_equal_approx(sim_tm.weapon_solver._training_sweet_bonus_sec, 0.0)
	)
	sim_tm.economy.meta.training_mastery.merge_session_records({"bp_hits": 200, "derby_best_medal": 3})
	sim_tm.step(DT)
	var ws_r5_ok: bool = (
		is_equal_approx(sim_tm.weapon_solver._training_power_mult, 1.10)
		and is_equal_approx(sim_tm.weapon_solver._training_sweet_bonus_sec, 0.005)
	)
	_assert(
		r0_ok and r1_ok and r2_ok and r3_ok and r4_ok and r5_ok and ws_r0_ok and ws_r5_ok,
		"M26B TrainingMastery & WeaponSolver: ranks(0..5)=%s/%s/%s/%s/%s/%s ws(R0/R5)=%s/%s"
		% [str(r0_ok), str(r1_ok), str(r2_ok), str(r3_ok), str(r4_ok), str(r5_ok), str(ws_r0_ok), str(ws_r5_ok)]
	)


# ==============================================================================
# 26v. Milestone 27 — Release 27A: Rebalanced Derby (9K/16K/22K), Pitch MPH & Title Entry
# ==============================================================================
func _test_milestone27a_training_grounds_polish_rebalance_and_title_entry() -> void:
	print("--- Milestone 27A: Rebalanced Derby (9K/16K/22K), Pitch Radar MPH & Direct Title Entry ---")
	var medals_ok: bool = (
		TrainingGroundsActivitiesScript.MEDAL_BRONZE_SCORE == 9000
		and TrainingGroundsActivitiesScript.MEDAL_SILVER_SCORE == 16000
		and TrainingGroundsActivitiesScript.MEDAL_GOLD_SCORE == 22000
		and TrainingGroundsActivitiesScript.compute_derby_medal(8999) == 0
		and TrainingGroundsActivitiesScript.compute_derby_medal(9000) == 1
		and TrainingGroundsActivitiesScript.compute_derby_medal(16000) == 2
		and TrainingGroundsActivitiesScript.compute_derby_medal(22000) == 3
	)
	var pitch_mph_ok: bool = (TrainingGroundsActivitiesScript.PITCH_TYPES.size() == 4)
	for pt: Dictionary in TrainingGroundsActivitiesScript.PITCH_TYPES:
		if int(pt.get("mph", 0)) < 65:
			pitch_mph_ok = false

	# Direct entry from GamePhase.TITLE transitions immediately to PLAYING with emergence_timer == 0.0
	var sim_t27 := GameSim.new()
	sim_t27.load_incremental_stage(0, 0, 1, false)
	sim_t27.phase = VoxelTypes.GamePhase.TITLE
	sim_t27.emergence_timer = 1.5
	var mc_t27 := GameModeControllerScript.new()
	var ent_res: Dictionary = mc_t27.enter_batting_cage(sim_t27, 0, BattingCageStateScript.Activity.BATTING_PRACTICE)
	var snap_bp: Dictionary = sim_t27.batting_cage.get_snapshot()
	var title_entry_ok: bool = (
		bool(ent_res.get("ok", false))
		and sim_t27.phase == VoxelTypes.GamePhase.PLAYING
		and is_equal_approx(sim_t27.emergence_timer, 0.0)
		and int(snap_bp.get("pitch_speed_mph", 0)) >= 65
	)
	var exit_ok: bool = mc_t27.exit_to_career(sim_t27) and mc_t27.is_career_mode()
	_assert(
		medals_ok and pitch_mph_ok and title_entry_ok and exit_ok,
		"M27A Derby Rebalance (9K/16K/22K), Pitch MPH & Direct Title Entry: medals=%s mph=%s titleEntry=%s exit=%s"
		% [str(medals_ok), str(pitch_mph_ok), str(title_entry_ok), str(exit_ok)]
	)


# ==============================================================================
# 26w. Milestone 27 — Release 27B: Opening Anti-Snowball & Foundry Vaults
# ==============================================================================
func _test_milestone27b_opening_anti_snowball_and_foundry_vaults() -> void:
	print("--- Milestone 27B: Opening Anti-Snowball (Humble Lv1 Crew, Smooth Crater Curve & Foundry Vaults) ---")

	# 1) Humble Lv-1 Pitching Cannon & Rookie Batter helper damage (< 1.2x starter ball dmg, NOT >= 2.0x)
	var sim_w := GameSim.new()
	sim_w.load_incremental_stage(0, 0, 1, false)
	sim_w.economy.levels["crew_pitching_cannon"] = 1
	sim_w.economy.levels["crew_rookie_batter"] = 1
	sim_w.economy.recompute_stats()
	sim_w.workers.sync_from_economy(sim_w.economy, sim_w._court_min(), sim_w._court_max())
	sim_w.phase = VoxelTypes.GamePhase.PLAYING
	var starter_dmg: float = float(sim_w.economy.cached_ball_dmg)
	var cannon_dmg: float = -1.0
	for _tk: int in range(600):
		sim_w.step(DT)
		for b: VoxelTypes.BallState in sim_w.balls:
			if b != null and b.active and b.worker_shot:
				cannon_dmg = b.dmg_mult
				break
		if cannon_dmg > 0.0:
			break
	var humble_crew_ok: bool = (cannon_dmg > 0.0 and cannon_dmg < starter_dmg * 1.2)

	# 2) Smooth Stage 1 -> Stage 2 CareerPacing radius_scale (< 0.45 with starter upgrades) & full 1.0 post-Ascension
	var sim_s2 := GameSim.new()
	sim_s2.load_incremental_stage(1, 0, 1, false)
	sim_s2.economy.levels["upg_crater_radius"] = 1
	sim_s2.economy.levels["upg_ball_dmg"] = 2
	sim_s2.economy.levels["upg_charge_swing"] = 1
	var cp27 := CareerPacingScript.new()
	var r_s2: float = cp27.radius_scale(sim_s2)
	sim_s2.economy.total_ascensions = 1
	var r_s2_asc: float = cp27.radius_scale(sim_s2)
	var curve_ok: bool = (r_s2 > 0.15 and r_s2 < 0.45 and is_equal_approx(r_s2_asc, 1.0))

	# 3) Stage 1 Fortified Brick Foundry: 7 grounded cores, reinforced furnace blast bulkheads & struct_hp >= 350,000
	var g_f := VoxelGrid.new()
	StageBuilder.build_incremental_stage(1, 0, 1, g_f)
	var f_struct_hp: int = 0
	for i: int in range(g_f.materials.size()):
		var mid: int = g_f.materials[i]
		if mid != 0 and (g_f.flags[i] & VoxelGrid.FLAG_TERRAIN) == 0:
			f_struct_hp += int(g_f.hp[i])
	var bulkhead_ok: bool = (
		g_f.get_mat(17, 7, 44) == VoxelPalettes.MAT_REINFORCED
		and g_f.get_mat(46, 7, 44) == VoxelPalettes.MAT_REINFORCED
		and g_f.get_mat(12, 5, 44) == VoxelPalettes.MAT_REINFORCED
		and g_f.get_mat(49, 5, 44) == VoxelPalettes.MAT_REINFORCED
	)
	_assert(
		humble_crew_ok and curve_ok and g_f.total_cores == 7 and bulkhead_ok and f_struct_hp >= 350000,
		"M27B Opening Anti-Snowball & Foundry Vaults: lv1CrewDmg=%.2f(<%.2f) stg2Scale=%.2f->%.2f foundryCores=%d bulkheads=%s structHP=%d"
		% [cannon_dmg, starter_dmg * 1.2, r_s2, r_s2_asc, g_f.total_cores, str(bulkhead_ok), f_struct_hp]
	)


# ==============================================================================
# 27. Wave 1 Steam Polish: Auto-Record Replays, MusicDirector & Hygiene Gate
# ==============================================================================
func _test_wave1_polish_and_architecture_hygiene() -> void:
	print("--- Wave 1 Steam Polish: Auto-Record Replays, MusicDirector & Hygiene Gate ---")

	# 1) Auto-Record Replays on stage load & has_valid_replay_recording()
	var sim_r := GameSim.new()
	sim_r.load_incremental_stage(0, 0, 1, false)
	var auto_rec_started: bool = sim_r.replay.is_recording()
	var valid_before_step: bool = sim_r.has_valid_replay_recording()
	for _t: int in range(12):
		sim_r.step(DT)
	var valid_after_step: bool = sim_r.has_valid_replay_recording()
	var rec_snap: Dictionary = sim_r.stop_replay_recording()
	var play_ok: bool = sim_r.start_replay_playback(rec_snap)
	var rec_not_clobbering_play: bool = sim_r.is_replay_playing() and not sim_r.replay.is_recording()
	sim_r.stop_replay_playback()
	_assert(
		auto_rec_started and not valid_before_step and valid_after_step and play_ok and rec_not_clobbering_play,
		"Wave1 Auto-Record Replays: auto-starts on stage load, valid after 12 ticks (%d) & playback never clobbered"
		% int(rec_snap.get("total_ticks", 0))
	)

	# 2) MusicDirector 4-stem synthesis (bar-locked 32 kHz LOOP_FORWARD) & adaptive state mixing
	var stems: Dictionary = MusicDirectorScript.build_all_stems()
	var stems_ok: bool = (stems.size() == 4)
	for sname: StringName in MusicDirectorScript.STEM_NAMES:
		var wav: AudioStreamWAV = stems.get(sname, null) as AudioStreamWAV
		if (
			wav == null
			or wav.mix_rate != MusicDirectorScript.SAMPLE_RATE
			or wav.loop_mode != AudioStreamWAV.LOOP_FORWARD
			or wav.loop_end != MusicDirectorScript.LOOP_SAMPLES
			or wav.data.size() != MusicDirectorScript.LOOP_SAMPLES * 2
		):
			stems_ok = false
	var md: Node = MusicDirectorScript.new()
	root.add_child(md)
	for _i: int in range(30):
		md.call("sync_music_state", VoxelTypes.GamePhase.TITLE, 0, false, false, 0.08)
	var g_title: PackedFloat32Array = md.call("get_stem_gains").duplicate()
	for _i: int in range(30):
		md.call("sync_music_state", VoxelTypes.GamePhase.PLAYING, 15, true, false, 0.08)
	var g_hype: PackedFloat32Array = md.call("get_stem_gains").duplicate()
	for _i: int in range(30):
		md.call("sync_music_state", VoxelTypes.GamePhase.PLAYING, 4, false, true, 0.08)
	var g_boss: PackedFloat32Array = md.call("get_stem_gains").duplicate()
	md.call("set_music_volume_linear", 0.42)
	var vol_set_ok: bool = is_equal_approx(float(md.get("_music_vol")), 0.42)
	md.free()
	_assert(
		stems_ok
		and g_title[0] > 0.70 and g_title[1] < 0.40
		and g_hype[1] > 0.85 and g_hype[2] > 0.85
		and g_boss[3] > 0.85 and g_boss[1] < 0.75
		and vol_set_ok,
		"Wave1 MusicDirector: 4 bar-locked 32kHz stems synthesized, Title/Hype/Boss fades verified & 0 leaks"
	)

	# 3) Architecture & Hygiene Gate: line caps, 35.00 KB caps, 0 first-party has_method, 0 stray verify_*.gd
	var line_caps: Dictionary = {
		"res://scripts/incremental/save_manager.gd": 950,
		"res://scripts/sim/sim_event_ingestor.gd": 1000,
		"res://scripts/incremental/economy_state.gd": 1200,
		"res://scripts/sim/game_sim.gd": 1200,
	}
	var line_budget_ok: bool = true
	var line_fail_msg: String = ""
	for p: String in line_caps.keys():
		var fa: FileAccess = FileAccess.open(p, FileAccess.READ)
		if fa == null:
			line_budget_ok = false
			line_fail_msg = "missing " + p
			break
		var ln_cnt: int = fa.get_as_text().split("\n").size()
		fa.close()
		if ln_cnt >= int(line_caps[p]):
			line_budget_ok = false
			line_fail_msg = "%s=%dL>=%dL" % [p, ln_cnt, int(line_caps[p])]
			break

	var byte_caps: Array[String] = [
		"res://scripts/main.gd",
		"res://scripts/sim/swept_physics.gd",
		"res://scripts/sim/voxel_grid.gd",
		"res://scripts/ui/hud.gd",
		"res://scripts/ui/hud_overlays.gd",
		"res://scripts/view/arena_controller.gd",
		"res://scripts/view/audio_manager.gd",
	]
	var byte_budget_ok: bool = true
	var byte_fail_msg: String = ""
	for bp: String in byte_caps:
		var fa2: FileAccess = FileAccess.open(bp, FileAccess.READ)
		if fa2 == null or fa2.get_length() > 35840:
			byte_budget_ok = false
			byte_fail_msg = "%s=%dB" % [bp, fa2.get_length() if fa2 != null else -1]
			break
		fa2.close()

	var first_party_has_method: Array[String] = []
	var stray_verify: Array[String] = []
	_scan_hygiene_dir("res://scripts", first_party_has_method, stray_verify)
	_scan_hygiene_dir("res://tests", [], stray_verify)
	var root_dir: DirAccess = DirAccess.open("res://")
	if root_dir != null:
		root_dir.list_dir_begin()
		var rf: String = root_dir.get_next()
		while not rf.is_empty():
			if not root_dir.current_is_dir() and rf.begins_with("verify_") and rf.ends_with(".gd"):
				stray_verify.append(rf)
			rf = root_dir.get_next()
		root_dir.list_dir_end()
	var currency_count_ok: bool = (CurrencyLedgerScript.IDS.size() == 5)
	_assert(
		line_budget_ok and byte_budget_ok and currency_count_ok and first_party_has_method.is_empty() and stray_verify.is_empty(),
		"Wave1 Hygiene Gate: line caps (%s), <=35KB caps (%s), currencies=%d, 0 first-party has_method (%d), 0 stray verify_*.gd (%d)"
		% [
			"OK" if line_budget_ok else line_fail_msg,
			"OK" if byte_budget_ok else byte_fail_msg,
			CurrencyLedgerScript.IDS.size(),
			first_party_has_method.size(),
			stray_verify.size(),
		]
	)


func _scan_hygiene_dir(dir_path: String, out_has_method: Array, out_stray_verify: Array) -> void:
	var d: DirAccess = DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fn: String = d.get_next()
	while not fn.is_empty():
		if not fn.begins_with("."):
			var full: String = dir_path.path_join(fn)
			if d.current_is_dir():
				_scan_hygiene_dir(full, out_has_method, out_stray_verify)
			elif fn.ends_with(".gd"):
				if fn.begins_with("verify_"):
					out_stray_verify.append(full)
				if out_has_method != null and dir_path.begins_with("res://scripts"):
					var fa: FileAccess = FileAccess.open(full, FileAccess.READ)
					if fa != null:
						var lines: PackedStringArray = fa.get_as_text().split("\n")
						fa.close()
						for li: int in range(lines.size()):
							var s: String = lines[li].strip_edges()
							if s.begins_with("#") or not s.contains("has_method("):
								continue
							if s.contains("_steam.has_method(") or s.contains("kernel.has_method(") or s.contains("_shared_kernel.has_method(") or s.contains("ClassDB.class_has_method("):
								continue
							out_has_method.append("%s:%d" % [full, li + 1])
		fn = d.get_next()
	d.list_dir_end()
