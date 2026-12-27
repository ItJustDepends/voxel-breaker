class_name PanelDeckCoordinator
extends RefCounted

## Manages the 5 non-pausing overlay panels (ShopDrawer, ForemanReport, EvolutionPanel,
## PrestigeTreePanel, MuseumPanel), unified CommandDeckBar, SettingsMenu pause/M4 settings,
## Save Export/Import UI feedback, Contract key/joypad routing, and panel signal wiring.

const ShopDrawerScript := preload("res://scripts/ui/shop_drawer.gd")
const ForemanReportScript := preload("res://scripts/ui/foreman_report.gd")
const EvolutionPanelScript := preload("res://scripts/ui/evolution_panel.gd")
const PrestigeTreePanelScript := preload("res://scripts/ui/prestige_tree_panel.gd")
const MuseumPanelScript := preload("res://scripts/ui/museum_panel.gd")
const TrialsPanelScript := preload("res://scripts/ui/trials_panel.gd")
const BattingCagePanelScript := preload("res://scripts/ui/batting_cage_panel.gd")
const BuildingMilestoneStripScript := preload("res://scripts/ui/building_milestone_strip.gd")
const AscensionCeremonyScript := preload("res://scripts/ui/ascension_ceremony_overlay.gd")
const UpgradePreviewScript := preload("res://scripts/incremental/upgrade_preview.gd")
const ManagerModeScript := preload("res://scripts/sim/manager_mode_controller.gd")
const GameModeControllerScript := preload("res://scripts/session/game_mode_controller.gd")
const StageEditorUiScript := preload("res://scripts/ui/stage_editor_ui.gd")
const StageEditorSessionScript := preload("res://scripts/sim/stage_editor_session.gd")
const InputGlyphsScript := preload("res://scripts/ui/input_glyphs.gd")
const ReleaseConfigScript := preload("res://scripts/config/release_config.gd")
const CommandDeckBarScript := preload("res://scripts/ui/command_deck_bar.gd")
const UiUnlockDirectorScript := preload("res://scripts/ui/ui_unlock_director.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const SettingsManagerScript := preload("res://scripts/steam/settings_manager.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")
const PersistenceCoordinatorScript := preload("res://scripts/session/persistence_coordinator.gd")
const ReplaySessionControllerScript := preload("res://scripts/session/replay_session_controller.gd")

const SHOP_DRAWER_SCENE_PATH := "res://scenes/ui/shop_drawer.tscn"
const SETTINGS_SCENE_PATH := "res://scenes/ui/settings_menu.tscn"

var shop_drawer: ShopDrawerScript
var foreman_report: ForemanReportScript
var evolution_panel: EvolutionPanelScript
var prestige_panel: PrestigeTreePanelScript
var museum_panel: MuseumPanelScript
var trials_panel: TrialsPanelScript
var batting_cage_panel: BattingCagePanelScript
var milestone_strip: BuildingMilestoneStripScript
var ascension_ceremony: AscensionCeremonyScript
var stage_editor_ui: StageEditorUiScript
var stage_editor_session: StageEditorSessionScript
var command_deck: CommandDeckBarScript
var settings_menu: SettingsMenu
var input_device: int = InputGlyphsScript.Device.KBM
var manager_mode: ManagerModeScript = ManagerModeScript.new()
var ui_unlocks: UiUnlockDirectorScript = UiUnlockDirectorScript.new()
var _ui_unlocks_seeded: bool = false
var _hud_ref: HudController = null
var stage_editor_open: bool = false
var trailer_mode: bool = false
var _ed_orbit_held: bool = false
var _ed_look: Vector2 = Vector2.ZERO
var _ed_zoom: float = 0.0


func mount_panels(parent: Node) -> void:
	shop_drawer = _mount_scene(parent, "ShopDrawer", SHOP_DRAWER_SCENE_PATH) as ShopDrawerScript
	settings_menu = _mount_scene(parent, "SettingsMenu", SETTINGS_SCENE_PATH) as SettingsMenu
	foreman_report = _mount_script_node(parent, "ForemanReport", ForemanReportScript) as ForemanReportScript
	evolution_panel = _mount_script_node(parent, "EvolutionPanel", EvolutionPanelScript) as EvolutionPanelScript
	prestige_panel = _mount_script_node(parent, "PrestigeTreePanel", PrestigeTreePanelScript) as PrestigeTreePanelScript
	museum_panel = _mount_script_node(parent, "MuseumPanel", MuseumPanelScript) as MuseumPanelScript
	trials_panel = _mount_script_node(parent, "TrialsPanel", TrialsPanelScript) as TrialsPanelScript
	batting_cage_panel = _mount_script_node(parent, "BattingCagePanel", BattingCagePanelScript) as BattingCagePanelScript
	milestone_strip = _mount_script_node(parent, "BuildingMilestoneStrip", BuildingMilestoneStripScript) as BuildingMilestoneStripScript
	ascension_ceremony = _mount_script_node(parent, "AscensionCeremonyOverlay", AscensionCeremonyScript) as AscensionCeremonyScript
	stage_editor_ui = _mount_script_node(parent, "StageEditorUi", StageEditorUiScript) as StageEditorUiScript
	command_deck = _mount_script_node(parent, "CommandDeckBar", CommandDeckBarScript) as CommandDeckBarScript


func _mount_scene(parent: Node, node_name: String, scene_path: String) -> Node:
	var existing: Node = parent.get_node_or_null(node_name)
	if existing != null:
		return existing
	var ps := load(scene_path) as PackedScene
	if ps == null:
		return null
	var inst: Node = ps.instantiate()
	inst.name = node_name
	parent.add_child(inst)
	return inst


func _mount_script_node(parent: Node, node_name: String, script_cls: GDScript) -> Node:
	var existing: Node = parent.get_node_or_null(node_name)
	if existing != null:
		return existing
	var inst: Node = script_cls.new()
	inst.name = node_name
	parent.add_child(inst)
	return inst


func connect_all_signals(
	main_node: Node,
	hud: HudController,
	sim: GameSim,
	settings_node: SettingsManagerScript,
	steam_node: SteamBridgeScript
) -> void:
	if hud != null:
		_hud_ref = hud
		var notifications := hud.get_notifications()
		if notifications != null:
			notifications.offline_visibility_changed.connect(Callable(main_node, "_update_mouse_capture"))
		hud.play_requested.connect(Callable(main_node, "_on_play_requested"))
		if hud._overlays != null:
			hud._overlays.training_grounds_requested.connect(Callable(main_node, "_on_batting_cage_requested"))
		hud.daily_challenge_requested.connect(Callable(main_node, "_start_daily_challenge"))
		hud.exit_daily_requested.connect(Callable(main_node, "_exit_daily_challenge"))
		hud.photo_screenshot_requested.connect(Callable(main_node, "_save_photo_screenshot"))
		hud.photo_exit_requested.connect(Callable(main_node, "_exit_photo_mode"))
		hud.next_stage_requested.connect(Callable(main_node, "_on_next_stage_requested"))
		hud.restart_requested.connect(Callable(main_node, "_on_restart_requested"))
		hud.settings_requested.connect(Callable(main_node, "_on_toggle_pause"))
		hud.guide_requested.connect(Callable(main_node, "_open_guide"))
		hud.shop_requested.connect(Callable(main_node, "_toggle_shop"))
		hud.foreman_report_requested.connect(Callable(main_node, "_toggle_foreman_report"))
		hud.contract_accept_requested.connect(Callable(main_node, "_on_contract_accept"))
		hud.contract_skip_requested.connect(Callable(main_node, "_on_contract_skip"))
	if shop_drawer != null:
		shop_drawer.upgrade_bought.connect(Callable(main_node, "_on_upgrade_bought"))
		shop_drawer.ascend_requested.connect(Callable(main_node, "_on_ascend_requested"))
		shop_drawer.farm_tier_toggled.connect(Callable(main_node, "_on_farm_tier_toggled"))
		shop_drawer.evolution_panel_requested.connect(Callable(main_node, "_toggle_evolution_panel"))
		shop_drawer.prestige_panel_requested.connect(Callable(main_node, "_toggle_prestige_panel"))
		shop_drawer.museum_panel_requested.connect(Callable(main_node, "_toggle_museum_panel"))
		shop_drawer.closed.connect(Callable(main_node, "_on_shop_closed"))
	if foreman_report != null:
		foreman_report.closed.connect(Callable(main_node, "_on_modal_panel_closed"))
	if evolution_panel != null:
		evolution_panel.evolution_unlock_requested.connect(Callable(main_node, "_on_evolution_unlock_requested"))
		evolution_panel.evolution_select_requested.connect(Callable(main_node, "_on_evolution_select_requested"))
		evolution_panel.closed.connect(Callable(main_node, "_on_modal_panel_closed"))
	if prestige_panel != null:
		prestige_panel.prestige_node_buy_requested.connect(Callable(main_node, "_on_prestige_node_buy_requested"))
		prestige_panel.prestige_respec_requested.connect(Callable(main_node, "_on_prestige_respec_requested"))
		prestige_panel.foreman_config_changed.connect(Callable(main_node, "_on_foreman_config_changed"))
		prestige_panel.closed.connect(Callable(main_node, "_on_modal_panel_closed"))
	if museum_panel != null:
		museum_panel.equip_item_requested.connect(Callable(main_node, "_on_equip_item_requested"))
		museum_panel.unequip_slot_requested.connect(Callable(main_node, "_on_unequip_slot_requested"))
		museum_panel.play_sample_vox_requested.connect(Callable(main_node, "_on_play_sample_vox_requested"))
		museum_panel.play_custom_vox_path_requested.connect(Callable(main_node, "_on_play_custom_vox_path_requested"))
		museum_panel.open_stage_editor_requested.connect(Callable(main_node, "_on_open_stage_editor_requested"))
		museum_panel.character_unlock_requested.connect(Callable(main_node, "_on_character_unlock_requested"))
		museum_panel.character_select_requested.connect(Callable(main_node, "_on_character_select_requested"))
		museum_panel.closed.connect(Callable(main_node, "_on_modal_panel_closed"))
	if trials_panel != null:
		trials_panel.trial_start_requested.connect(Callable(main_node, "_on_trial_start_requested"))
		trials_panel.trial_exit_requested.connect(Callable(main_node, "_on_trial_exit_requested"))
		trials_panel.clubhouse_3d_requested.connect(Callable(main_node, "_on_clubhouse_3d_requested"))
		trials_panel.closed.connect(Callable(main_node, "_on_modal_panel_closed"))
	if stage_editor_ui != null:
		stage_editor_ui.brush_selected.connect(func(b: int) -> void:
			if stage_editor_session != null: stage_editor_session.set_brush(b); sync_stage_editor(main_node.arena)
		)
		stage_editor_ui.material_selected.connect(func(p: int) -> void:
			if stage_editor_session != null: stage_editor_session.set_material_palette_index(p); sync_stage_editor(main_node.arena)
		)
		stage_editor_ui.mirror_toggled.connect(func(on: bool) -> void:
			if stage_editor_session != null: stage_editor_session.set_x_mirror(on); sync_stage_editor(main_node.arena)
		)
		stage_editor_ui.undo_requested.connect(func() -> void:
			if stage_editor_session != null and stage_editor_session.undo(): sync_stage_editor(main_node.arena)
		)
		stage_editor_ui.redo_requested.connect(func() -> void:
			if stage_editor_session != null and stage_editor_session.redo(): sync_stage_editor(main_node.arena)
		)
		stage_editor_ui.starter_requested.connect(func() -> void:
			if stage_editor_session != null: stage_editor_session.seed_starter_structure(); sync_stage_editor(main_node.arena)
		)
		stage_editor_ui.clear_requested.connect(func() -> void:
			if stage_editor_session != null: stage_editor_session.clear_canvas(); sync_stage_editor(main_node.arena)
		)
		stage_editor_ui.test_stage_requested.connect(Callable(main_node, "_on_ed_test"))
		stage_editor_ui.save_vox_requested.connect(func(sn: String) -> void:
			_save_editor_vox(sn)
		)
		stage_editor_ui.workshop_requested.connect(func() -> void:
			_publish_editor_workshop(steam_node)
		)
		stage_editor_ui.exit_requested.connect(Callable(main_node, "_on_ed_exit"))
	if command_deck != null:
		command_deck.panel_selected.connect(Callable(main_node, "_open_panel_by_id"))
	if settings_menu != null:
		settings_menu.resume_requested.connect(Callable(main_node, "_on_resume_requested"))
		settings_menu.restart_requested.connect(Callable(main_node, "_on_restart_requested"))
		settings_menu.quit_requested.connect(Callable(main_node, "_on_quit_requested"))
		settings_menu.hide_contract_offers_toggled.connect(Callable(main_node, "_on_hide_contract_offers_toggled"))
		settings_menu.damage_density_changed.connect(Callable(main_node, "_on_damage_density_changed"))
		settings_menu.camera_shake_changed.connect(Callable(main_node, "_on_camera_shake_changed"))
		settings_menu.colorblind_toggled.connect(Callable(main_node, "_on_colorblind_toggled"))
		settings_menu.cinematics_toggled.connect(Callable(main_node, "_on_cinematics_toggled"))
		settings_menu.cosmetic_trail_selected.connect(Callable(main_node, "_on_cosmetic_trail_selected"))
		settings_menu.save_export_requested.connect(Callable(main_node, "_on_save_export_requested"))
		settings_menu.save_import_confirmed.connect(Callable(main_node, "_on_save_import_confirmed"))
		if sim != null and sim.economy != null:
			settings_menu.sync_m4_economy(sim.economy)
	if settings_node != null:
		var cb_cfg := Callable(main_node, "_on_settings_changed")
		if not settings_node.settings_changed.is_connected(cb_cfg):
			settings_node.settings_changed.connect(cb_cfg)
	if steam_node != null:
		var cb_ach := Callable(main_node, "_on_achievement_unlocked")
		if not steam_node.achievement_unlocked.is_connected(cb_ach):
			steam_node.achievement_unlocked.connect(cb_ach)
	_connect_m20_signals(main_node, sim, settings_node)
	_connect_m21b_signals(main_node, hud, sim)


func _connect_m20_signals(main_node: Node, sim: GameSim, settings_node: SettingsManagerScript) -> void:
	if shop_drawer != null:
		shop_drawer.upgrade_pin_toggled.connect(func(uid: String) -> void:
			if sim != null and sim.economy != null:
				sim.economy.toggle_pin_upgrade(uid); refresh_shop_drawer(sim); main_node.call("_save_incremental_state")
		)
		shop_drawer.upgrade_queue_added.connect(func(uid: String) -> void:
			if sim != null and sim.economy != null and sim.auto_foreman != null and sim.auto_foreman.enqueue_upgrade(uid):
				sim.economy.foreman_config = sim.auto_foreman.to_dict()
				refresh_shop_drawer(sim)
				if prestige_panel != null: prestige_panel.refresh(sim.economy)
				main_node.call("_save_incremental_state")
		)
	if prestige_panel != null:
		prestige_panel.foreman_queue_removed.connect(func(idx: int) -> void:
			if sim != null and sim.economy != null and sim.auto_foreman != null and sim.auto_foreman.dequeue_at(idx):
				sim.economy.foreman_config = sim.auto_foreman.to_dict()
				prestige_panel.refresh(sim.economy); main_node.call("_save_incremental_state")
		)
		prestige_panel.foreman_queue_cleared.connect(func() -> void:
			if sim != null and sim.economy != null and sim.auto_foreman != null:
				sim.auto_foreman.clear_queue(); sim.economy.foreman_config = sim.auto_foreman.to_dict()
				prestige_panel.refresh(sim.economy); main_node.call("_save_incremental_state")
		)
	if museum_panel != null:
		museum_panel.batting_cage_requested.connect(Callable(main_node, "_on_batting_cage_requested"))
		museum_panel.preset_save_requested.connect(func(slot_idx: int) -> void:
			if sim != null and sim.economy != null:
				sim.economy.save_build_preset(slot_idx); museum_panel.refresh(sim.economy); main_node.call("_save_incremental_state")
		)
		museum_panel.preset_load_requested.connect(func(slot_idx: int) -> void:
			if _apply_preset_live(sim, slot_idx):
				museum_panel.refresh(sim.economy); refresh_shop_drawer(sim)
				if prestige_panel != null: prestige_panel.refresh(sim.economy)
				main_node.call("_save_incremental_state")
		)
	if settings_menu != null and settings_node != null:
		settings_menu.debris_density_changed.connect(func(v: float) -> void: settings_node.set_setting("debris_density", v, true))
		settings_menu.flash_intensity_changed.connect(func(v: float) -> void: settings_node.set_setting("flash_intensity", v, true))
		settings_menu.background_perf_toggled.connect(func(on: bool) -> void: settings_node.set_setting("background_perf_mode", on, true))
	if batting_cage_panel != null:
		batting_cage_panel.stage_selected.connect(func(idx: int) -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.spawn_stage(sim, idx); main_node.call("_reset_view_from_sim", false)
		)
		batting_cage_panel.reset_structure_requested.connect(func() -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.reset_structure(sim); main_node.call("_reset_view_from_sim", false)
		)
		batting_cage_panel.exit_cage_requested.connect(Callable(main_node, "exit_temporary_mode"))
		batting_cage_panel.unlimited_balls_toggled.connect(func(on: bool) -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.set_unlimited_balls(on)
		)
		batting_cage_panel.element_selected.connect(func(el: int) -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.set_forced_element(sim, el)
		)
		batting_cage_panel.slow_mo_selected.connect(func(sc: float) -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.set_slow_mo(sc)
		)
		batting_cage_panel.preset_load_requested.connect(func(slot_idx: int) -> void:
			_apply_preset_live(sim, slot_idx)
		)
		batting_cage_panel.capture_baseline_requested.connect(func() -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.capture_baseline_a(sim)
		)
		batting_cage_panel.clear_baseline_requested.connect(func() -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.clear_baseline_a()
		)
		batting_cage_panel.activity_selected.connect(func(act: int) -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.set_activity(sim, act); main_node.call("_reset_view_from_sim", false)
		)
		batting_cage_panel.pitch_now_requested.connect(func() -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.request_pitch_now()
		)
		batting_cage_panel.new_derby_round_requested.connect(func() -> void:
			if sim != null and sim.batting_cage != null: sim.batting_cage.start_new_derby_round(sim); main_node.call("_reset_view_from_sim", false)
		)


func _apply_preset_live(sim: GameSim, slot_idx: int) -> bool:
	if sim == null or sim.economy == null or not sim.economy.apply_build_preset(slot_idx):
		return false
	sim.select_character(sim.economy.active_character_id)
	if sim.auto_foreman != null:
		sim.auto_foreman.from_dict(sim.economy.foreman_config)
	if sim.workers != null:
		sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
	return true


func _connect_m21b_signals(main_node: Node, hud: HudController, sim: GameSim) -> void:
	if hud == null:
		return
	hud.speed_cycle_requested.connect(func() -> void:
		if sim != null and sim.speed_ctrl != null: sim.speed_ctrl.cycle_speed(sim.economy)
	)
	hud.play_mode_toggle_requested.connect(Callable(main_node, "_toggle_play_mode"))
	var notifs := hud.get_notifications()
	if notifs != null:
		notifs.workshop_from_summary_requested.connect(Callable(main_node, "_toggle_shop"))
		notifs.next_stage_from_summary_requested.connect(Callable(main_node, "_on_next_stage_requested"))
	if museum_panel != null:
		museum_panel.crew_favorite_toggled.connect(func(emp_id: String) -> void:
			if sim != null and sim.economy != null and sim.economy.meta != null and sim.economy.meta.crew_roster != null:
				sim.economy.meta.crew_roster.toggle_favorite(emp_id)
				museum_panel.refresh(sim.economy)
				main_node.call("_save_incremental_state")
		)
	if ascension_ceremony != null:
		ascension_ceremony.ceremony_dim_changed.connect(func(dim_t: float) -> void:
			if main_node.arena != null: main_node.arena.set_ceremony_dim(dim_t)
		)
		ascension_ceremony.ceremony_confirmed.connect(Callable(main_node, "_on_ascend_confirmed"))


func is_manager_mode() -> bool:
	return manager_mode != null and manager_mode.is_manager_mode()


static func is_text_input_focused(vp: Viewport) -> bool:
	var fo: Control = vp.gui_get_focus_owner() if vp != null else null
	return fo is LineEdit or fo is TextEdit


func toggle_play_mode(sim: GameSim, arena: ArenaController, hud: HudController) -> bool:
	if sim == null or sim.phase == VoxelTypes.GamePhase.TITLE or manager_mode == null:
		return false
	manager_mode.toggle_mode()
	var is_mgr: bool = manager_mode.is_manager_mode()
	if arena != null:
		arena.set_manager_mode(is_mgr)
	if is_mgr:
		if is_foreman_open(): foreman_report.close_report()
		if is_evolution_open(): evolution_panel.close_panel()
		if is_prestige_open(): prestige_panel.close_panel()
		if is_museum_open(): museum_panel.close_panel()
		if is_trials_open(): trials_panel.close_panel()
		if shop_drawer != null:
			shop_drawer.open_drawer(sim.economy)
		if hud != null:
			hud.set_shop_open_state(true)
	else:
		if is_shop_open():
			shop_drawer.close_drawer()
		if hud != null:
			hud.set_shop_open_state(false)
	sync_command_deck(sim, false)
	if hud != null:
		if is_mgr and hud._onboarding != null:
			hud._onboarding.mark_manager_mode_tried()
		hud.set_manager_mode_ui(is_mgr)
		hud.trigger_callout(
			"MANAGER MODE — WATCH & MANAGE [M]" if is_mgr else "SLUGGER MODE — MANUAL BATTING [M]",
			Color(1.0, 0.82, 0.24) if is_mgr else Color(0.22, 0.92, 1.0),
			5,
			1.5
		)
	return is_mgr


func apply_custom_vox_result(res: Dictionary, sim: GameSim, hud: HudController, paused: bool) -> bool:
	if not bool(res.get("ok", false)):
		if museum_panel != null: museum_panel.set_workshop_status(false, "Load failed: %s" % str(res.get("error", "invalid .vox")))
		return false
	close_all_panels_silent(sim, paused)
	if hud != null: hud.trigger_callout("CUSTOM .VOX STAGE LOADED!", Color(1.0, 0.82, 0.24), 6, 2.0)
	return true


func start_mastery_trial(sim: GameSim, mode_ctrl: GameModeControllerScript, hud: HudController, trial_id: String, paused: bool) -> bool:
	close_all_panels_silent(sim, paused)
	var res: Dictionary = mode_ctrl.enter_mastery_trial(sim, trial_id)
	if not bool(res.get("ok", false)):
		if hud != null: hud.trigger_callout("ASCEND 1x TO UNLOCK TRIALS!", Color(1.0, 0.45, 0.25), 5, 1.5)
		return false
	if hud != null: hud.trigger_callout("TRIAL: %s!" % str(res.get("name", trial_id)).to_upper(), Color(1.0, 0.82, 0.24), 6, 2.0)
	return true


func request_ascend(sim: GameSim, arena: ArenaController, persistence: PersistenceCoordinatorScript, settings_mgr: SettingsManagerScript, steam: SteamBridgeScript, is_headless: bool) -> void:
	if not open_ascension_ceremony(sim, settings_mgr):
		do_ascend(sim, arena, persistence, steam, is_headless)


static func show_offline_newspaper(hud: HudController, sim: GameSim, off: Dictionary) -> void:
	if hud == null or float(off.get("scrap", 0.0)) <= 0.0:
		return
	var n := hud.get_notifications()
	if n != null:
		var roster: Variant = sim.economy.meta.crew_roster if sim != null and sim.economy != null and sim.economy.meta != null else null
		n.show_offline_banner(float(off["seconds"]), float(off["scrap"]), off["breakdown"], roster)


func open_ascension_ceremony(sim: GameSim, settings_mgr: SettingsManagerScript) -> bool:
	if ascension_ceremony == null or sim == null or sim.economy == null or not sim.economy.can_ascend():
		return false
	var econ := sim.economy
	var preview: Dictionary = UpgradePreviewScript.compute_ascension_preview(econ)
	var cur_stats := {
		"clear_sec": sim.stage_elapsed_sec,
		"buildings": maxi(1, econ.highest_stage_cleared),
		"max_collapse": econ.collection.largest_collapse_voxels if econ.collection != null else 0,
		"peak_sps": econ.ema_scrap_per_sec,
		"voxels": econ.collection.lifetime_voxels_destroyed if econ.collection != null else 0,
	}
	var comp: Dictionary = econ.meta.get_ascension_comparison(cur_stats) if econ.meta != null else {"has_previous": false, "current": cur_stats}
	var rm: bool = bool(settings_mgr.get_setting("reduced_motion", false)) if settings_mgr != null else false
	ascension_ceremony.open_ceremony(preview, comp, econ.total_ascensions > 0, rm)
	return true


func on_stage_loaded_intro(sim: GameSim, arena: ArenaController, hud: HudController, is_career: bool) -> void:
	var notifs := hud.get_notifications() if hud != null else null
	if notifs != null:
		notifs.hide_stage_summary()
	if not is_career or sim == null or arena == null or sim.phase == VoxelTypes.GamePhase.TITLE:
		return
	var skip_auto: bool = (sim.economy != null and sim.economy.farm_current_tier) or (sim.auto_foreman != null and sim.auto_foreman.enabled and sim.auto_foreman.auto_stage_advance)
	arena.start_stage_intro({"stage_name": sim.stage_name, "stage_number": sim.stage_number}, skip_auto)
	if not skip_auto and notifs != null:
		var mod_name: String = str(sim.get_active_modifier().get("name", ""))
		var meta: VoxelTypes.StageMetadata = sim.stage_meta
		var d_name: String = meta.district_name if meta != null else ""
		var d_bldg: String = meta.district_building_name if (meta != null and not meta.district_building_name.is_empty()) else sim.stage_name
		var d_mech: String = meta.district_mechanic if meta != null else ""
		notifs.show_stage_intro_banner(d_bldg, sim.stage_number, mod_name, d_name, d_mech)


func try_skip_intro_input(event: InputEvent, arena: ArenaController, hud: HudController) -> bool:
	var is_skip: bool = (event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_SPACE) or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed)
	return is_skip and try_skip_intro_sweep(arena, hud)


func try_skip_intro_sweep(arena: ArenaController, hud: HudController) -> bool:
	var cam_on: bool = arena != null and arena._cam_ctrl != null and arena._cam_ctrl.is_intro_sweep_active()
	var notifs := hud.get_notifications() if hud != null else null
	var ui_on: bool = notifs != null and notifs.is_intro_banner_active()
	if not cam_on and not ui_on:
		return false
	if arena != null:
		arena.skip_stage_intro()
	if notifs != null:
		notifs.hide_stage_intro_banner()
	return true


func sync_batting_cage(sim: GameSim, mode_ctrl: GameModeControllerScript) -> void:
	if milestone_strip != null:
		milestone_strip.sync_from_sim(sim, is_shop_open(), is_modal_panel_open() or stage_editor_open)
	if batting_cage_panel == null or sim == null or mode_ctrl == null:
		return
	var in_cage: bool = (mode_ctrl.active_mode == GameModeControllerScript.Mode.BATTING_CAGE) and sim.batting_cage != null and sim.batting_cage.active
	if in_cage != batting_cage_panel.is_cage_active():
		var stages: Array[Dictionary] = []
		if in_cage:
			stages = sim.batting_cage.get_available_stages(sim.economy)
		batting_cage_panel.set_cage_active(in_cage, stages)
	if in_cage:
		var mast: Dictionary = sim.economy.meta.training_mastery.get_rank_summary() if sim.economy != null and sim.economy.meta != null and sim.economy.meta.training_mastery != null else {}
		batting_cage_panel.sync_from_snapshot(sim.batting_cage.get_snapshot(), sim.batting_cage.get_comparison(), mast)


func is_shop_open() -> bool: return shop_drawer != null and shop_drawer.is_open()
func is_foreman_open() -> bool: return foreman_report != null and foreman_report.is_open()
func is_evolution_open() -> bool: return evolution_panel != null and evolution_panel.is_open()
func is_prestige_open() -> bool: return prestige_panel != null and prestige_panel.is_open()
func is_museum_open() -> bool: return museum_panel != null and museum_panel.is_open()
func is_trials_open() -> bool: return trials_panel != null and trials_panel.is_open()
func is_modal_panel_open() -> bool: return is_foreman_open() or is_evolution_open() or is_prestige_open() or is_museum_open() or is_trials_open()
func is_newspaper_open() -> bool:
	var notifications := _hud_ref.get_notifications() if is_instance_valid(_hud_ref) else null
	return notifications != null and notifications.is_offline_banner_active()


func is_any_panel_open() -> bool:
	return is_shop_open() or is_modal_panel_open() or is_newspaper_open()


func get_active_panel_id() -> String:
	if is_shop_open(): return "shop"
	if is_foreman_open(): return "foreman"
	if is_evolution_open(): return "evolve"
	if is_prestige_open(): return "prestige"
	if is_museum_open(): return "museum"
	if is_trials_open(): return "trials"
	return ""


func seed_ui_unlocks(sim: GameSim) -> void:
	if sim != null and sim.economy != null and ui_unlocks != null:
		ui_unlocks.seed_from_economy(sim.economy)
		_ui_unlocks_seeded = true


func poll_ui_unlock_notifications(sim: GameSim, hud: HudController) -> Array[Dictionary]:
	if sim == null or sim.economy == null or ui_unlocks == null:
		return []
	if not _ui_unlocks_seeded:
		ui_unlocks.seed_from_economy(sim.economy)
		_ui_unlocks_seeded = true
		return []
	var newly: Array[Dictionary] = ui_unlocks.poll_new_unlocks(sim.economy)
	if not newly.is_empty() and hud != null:
		var top: Dictionary = newly[0]
		var col: Color = Club.GOLD if str(top.get("kind", "")) == "panel" else Club.INFO
		hud.trigger_callout("UNLOCKED: %s" % str(top.get("title", "NEW MENU")).to_upper(), col, 5, 2.2)
	return newly


func sync_command_deck(sim: GameSim, paused: bool) -> void:
	if command_deck == null:
		return
	poll_ui_unlock_notifications(sim, _hud_ref)
	var force_vis: bool = is_manager_mode() and not paused and sim != null and sim.phase != VoxelTypes.GamePhase.TITLE
	command_deck.sync_state("" if paused else get_active_panel_id(), sim.economy if sim != null else null, force_vis)


func handle_deck_gamepad_input(event: InputEvent, paused: bool) -> bool:
	if not paused and not is_shop_open() and not is_modal_panel_open() and is_newspaper_open():
		if event.is_action_pressed("ui_accept"):
			_hud_ref.get_notifications().hide_offline_banner()
			return true
		return false
	if paused or not is_any_panel_open() or command_deck == null or not (event is InputEventJoypadButton):
		return false
	var deck_jb := event as InputEventJoypadButton
	if not deck_jb.pressed:
		return false
	if deck_jb.button_index == JOY_BUTTON_LEFT_SHOULDER:
		command_deck.cycle_panel(-1)
		return true
	if deck_jb.button_index == JOY_BUTTON_RIGHT_SHOULDER:
		command_deck.cycle_panel(1)
		return true
	return false


func close_topmost_panel() -> bool:
	if is_trials_open(): trials_panel.close_panel(); return true
	if is_museum_open(): museum_panel.close_panel(); return true
	if is_prestige_open(): prestige_panel.close_panel(); return true
	if is_evolution_open(): evolution_panel.close_panel(); return true
	if is_foreman_open(): foreman_report.close_report(); return true
	if is_shop_open(): shop_drawer.close_drawer(); return true
	if is_newspaper_open():
		_hud_ref.get_notifications().hide_offline_banner()
		return true
	return false


func close_all_panels_silent(sim: GameSim, paused: bool) -> void:
	if is_shop_open(): shop_drawer.close_drawer()
	if is_foreman_open(): foreman_report.close_report()
	if is_evolution_open(): evolution_panel.close_panel()
	if is_prestige_open(): prestige_panel.close_panel()
	if is_museum_open(): museum_panel.close_panel()
	if is_trials_open(): trials_panel.close_panel()
	sync_command_deck(sim, paused)


func refresh_shop_drawer(sim: GameSim) -> void:
	if shop_drawer != null and sim != null and sim.economy != null:
		shop_drawer.refresh(sim.economy)


func toggle_shop(sim: GameSim, hud: HudController, arena: ArenaController, settings_mgr: SettingsManagerScript, paused: bool) -> bool:
	if shop_drawer == null: return false
	if shop_drawer.is_open(): shop_drawer.close_drawer(); return false
	close_all_panels_silent(sim, paused)
	refresh_shop_drawer(sim)
	shop_drawer.open_drawer()
	sync_command_deck(sim, paused)
	if hud != null: hud.set_shop_open_state(true)
	if arena != null:
		arena.set_shop_open(not bool(settings_mgr.get_value("reduce_menu_motion", false)) if settings_mgr != null else true)
	return true


func toggle_foreman(sim: GameSim, hud: HudController, paused: bool) -> bool:
	if foreman_report == null or sim == null: return false
	if foreman_report.is_open(): foreman_report.close_report(); return false
	close_all_panels_silent(sim, paused)
	foreman_report.open_report(sim.economy, sim.last_away_report)
	sync_command_deck(sim, paused)
	if hud != null: hud.set_focus_blocked(true)
	return true


func toggle_evolution(sim: GameSim, hud: HudController, paused: bool) -> bool:
	if evolution_panel == null or sim == null: return false
	if evolution_panel.is_open(): evolution_panel.close_panel(); return false
	close_all_panels_silent(sim, paused)
	evolution_panel.open_panel(sim.economy)
	sync_command_deck(sim, paused)
	if hud != null: hud.set_focus_blocked(true)
	return true


func toggle_prestige(sim: GameSim, hud: HudController, paused: bool) -> bool:
	if prestige_panel == null or sim == null: return false
	if prestige_panel.is_open(): prestige_panel.close_panel(); return false
	close_all_panels_silent(sim, paused)
	prestige_panel.open_panel(sim.economy)
	sync_command_deck(sim, paused)
	if hud != null: hud.set_focus_blocked(true)
	return true


func toggle_museum(sim: GameSim, hud: HudController, steam_bridge: SteamBridgeScript, paused: bool) -> bool:
	if museum_panel == null or sim == null: return false
	if museum_panel.is_open(): museum_panel.close_panel(); return false
	close_all_panels_silent(sim, paused)
	var ws_list: Array[Dictionary] = steam_bridge.list_workshop_stages() if steam_bridge != null else CustomStageLoaderScript.list_local_custom_stages()
	museum_panel.open_panel(sim.economy, -1, ws_list)
	sync_command_deck(sim, paused)
	if hud != null: hud.set_focus_blocked(true)
	return true


func toggle_trials(sim: GameSim, hud: HudController, paused: bool) -> bool:
	if trials_panel == null or sim == null: return false
	if trials_panel.is_open(): trials_panel.close_panel(); return false
	close_all_panels_silent(sim, paused)
	var active_tid: String = sim.trials.active_trial_id if (sim.trials != null and sim.trials.active) else ""
	trials_panel.open_panel(sim.economy, active_tid)
	sync_command_deck(sim, paused)
	if hud != null: hud.set_focus_blocked(true)
	return true


static func set_clubhouse_dps_hud(hud: HudController, active: bool, snap: Dictionary = {}) -> void:
	if hud != null and hud._overlays != null and hud._overlays._notifications != null:
		hud._overlays._notifications.set_clubhouse_dps_bar(active, snap)


static func swing_clubhouse_dummy(sim: GameSim, arena: ArenaController, hud: HudController, steam: SteamBridgeScript) -> Dictionary:
	if sim == null or sim.dps_dummy == null: return {}
	var res: Dictionary = sim.dps_dummy.hit_dummy(sim, 0.0, true)
	var snap: Dictionary = sim.dps_dummy.get_snapshot()
	if arena != null:
		var cv := arena.get_clubhouse_3d_view()
		if cv != null: cv.sync_dummy(snap)
		if arena.audio != null: arena.audio.play_bat_hit(VoxelTypes.HitGrade.SWEET_SPOT, false, 1.0)
	if steam != null: steam.trigger_rumble(0.35, 0.72, 0.14, 3)
	set_clubhouse_dps_hud(hud, true, snap)
	return res


static func step_clubhouse_3d(delta: float, sim: GameSim, arena: ArenaController, hud: HudController, look_delta: Vector2) -> void:
	if sim != null and sim.dps_dummy != null:
		sim.dps_dummy.step(delta)
		var snap: Dictionary = sim.dps_dummy.get_snapshot()
		if arena != null:
			var mx: float = float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))
			arena.step_clubhouse_orbit(delta, look_delta, mx)
			var cv := arena.get_clubhouse_3d_view()
			if cv != null: cv.sync_dummy(snap)
		set_clubhouse_dps_hud(hud, true, snap)


func do_evolution_unlock(sim: GameSim, hud: HudController, steam: SteamBridgeScript, evo_id: String, paused: bool) -> bool:
	if sim == null or not sim.try_unlock_evolution(evo_id): return false
	if steam != null: steam.trigger_rumble(0.45, 0.78, 0.18, 3)
	var spec: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	if hud != null and not spec.is_empty():
		hud.trigger_callout("EVOLVED: %s!" % str(spec.get("name", evo_id)).to_upper(), Color(1.0, 0.82, 0.24), 5, 1.8)
	if evolution_panel != null: evolution_panel.refresh(sim.economy)
	refresh_shop_drawer(sim); sync_command_deck(sim, paused)
	return true


func do_evolution_select(sim: GameSim, evo_id: String) -> bool:
	if sim == null or not sim.select_evolution(evo_id): return false
	if evolution_panel != null: evolution_panel.refresh(sim.economy)
	return true


func do_prestige_buy(sim: GameSim, arena: ArenaController, steam: SteamBridgeScript, node_id: String) -> bool:
	if sim == null or not sim.try_buy_prestige_node(node_id): return false
	if arena != null and arena.audio != null: arena.audio.play_evolution_unlock(); arena.audio.play_organ_riff()
	if steam != null: steam.trigger_rumble(0.32, 0.58, 0.12, 2)
	if prestige_panel != null: prestige_panel.refresh(sim.economy)
	refresh_shop_drawer(sim)
	return true


func do_prestige_respec(sim: GameSim, hud: HudController) -> bool:
	if sim == null: return false
	var refunded: int = sim.respec_prestige_tree()
	if refunded <= 0: return false
	if hud != null: hud.trigger_callout("RESPEC COMPLETE: +%d PERMITS REFUNDED!" % refunded, Color(1.0, 0.82, 0.24), 5, 1.8)
	if prestige_panel != null: prestige_panel.refresh(sim.economy)
	refresh_shop_drawer(sim)
	return true


func do_foreman_config(sim: GameSim, cfg: Dictionary) -> bool:
	if sim == null: return false
	sim.set_foreman_config(cfg)
	if prestige_panel != null: prestige_panel.refresh(sim.economy)
	return true


func do_equip_item(sim: GameSim, item_id: String, paused: bool) -> bool:
	if sim == null or not sim.equip_item(item_id): return false
	if museum_panel != null: museum_panel.refresh(sim.economy)
	refresh_shop_drawer(sim); sync_command_deck(sim, paused)
	return true


func do_unequip_slot(sim: GameSim, slot: String, paused: bool) -> bool:
	if sim == null or not sim.unequip_slot(slot): return false
	if museum_panel != null: museum_panel.refresh(sim.economy)
	refresh_shop_drawer(sim); sync_command_deck(sim, paused)
	return true


func do_character_unlock(sim: GameSim, arena: ArenaController, steam: SteamBridgeScript, char_id: String, paused: bool) -> bool:
	if sim == null or not sim.try_unlock_character(char_id): return false
	if arena != null and arena.audio != null: arena.audio.play_evolution_unlock(); arena.audio.play_organ_riff()
	if steam != null: steam.trigger_rumble(0.48, 0.85, 0.20, 3)
	if museum_panel != null: museum_panel.refresh(sim.economy)
	refresh_shop_drawer(sim); sync_command_deck(sim, paused)
	return true


func do_character_select(sim: GameSim, steam: SteamBridgeScript, char_id: String) -> bool:
	if sim == null or not sim.select_character(char_id): return false
	if steam != null: steam.trigger_rumble(0.22, 0.35, 0.08, 2)
	if museum_panel != null: museum_panel.refresh(sim.economy)
	refresh_shop_drawer(sim)
	return true


func update_input_device(event: InputEvent, hud: HudController, steam: SteamBridgeScript) -> void:
	var is_deck: bool = steam != null and steam.is_steam_deck
	var next_dev: int = InputGlyphsScript.detect_from_event(event, input_device, is_deck)
	if next_dev == input_device:
		return
	input_device = next_dev
	if command_deck != null:
		command_deck.set_input_device(input_device)
	if hud != null and hud._onboarding != null:
		hud._onboarding.set_input_device(input_device)


func toggle_trailer_mode(arena: ArenaController, hud: HudController, sim: GameSim, paused: bool) -> bool:
	if arena == null: return false
	trailer_mode = not trailer_mode
	if trailer_mode:
		close_all_panels_silent(sim, paused)
		if stage_editor_open: close_stage_editor(arena, hud)
	arena.set_trailer_mode(trailer_mode)
	if hud != null:
		hud.visible = (not trailer_mode) and (not paused)
		hud.set_photo_mode(trailer_mode, "")
	if command_deck != null and trailer_mode:
		command_deck.sync_state("", null)
	return trailer_mode


static func check_demo_cap_banner(sim: GameSim, hud: HudController) -> bool:
	if sim == null or hud == null or hud._overlays == null or hud._overlays._notifications == null:
		return false
	var capped: bool = ReleaseConfigScript.is_stage_demo_capped(sim.stage_number)
	if capped:
		hud._overlays._notifications.show_demo_complete_banner(ReleaseConfigScript.get_demo_cta_text())
	else:
		hud._overlays._notifications.hide_demo_complete_banner()
	return capped


func open_stage_editor(sim: GameSim, arena: ArenaController, hud: HudController, paused: bool) -> void:
	if arena == null: return
	if trailer_mode: toggle_trailer_mode(arena, hud, sim, paused)
	close_all_panels_silent(sim, paused)
	if stage_editor_session == null:
		stage_editor_session = StageEditorSessionScript.new(true)
	stage_editor_open = true
	_ed_orbit_held = false; _ed_look = Vector2.ZERO; _ed_zoom = 0.0
	arena.set_stage_editor_mode(true, stage_editor_session)
	if hud != null: hud.visible = false
	if stage_editor_ui != null: stage_editor_ui.open_editor(stage_editor_session.get_stats())


func close_stage_editor(arena: ArenaController, hud: HudController) -> void:
	if not stage_editor_open: return
	stage_editor_open = false; _ed_orbit_held = false
	if arena != null: arena.set_stage_editor_mode(false)
	if stage_editor_ui != null: stage_editor_ui.close_editor()
	if hud != null: hud.visible = true


func sync_stage_editor(arena: ArenaController) -> void:
	if stage_editor_session == null: return
	if arena != null:
		var ev := arena.get_stage_editor_view()
		if ev != null: ev.sync_from_session(stage_editor_session)
	if stage_editor_ui != null: stage_editor_ui.sync_stats(stage_editor_session.get_stats())


func step_stage_editor(delta: float, arena: ArenaController) -> void:
	if not stage_editor_open or arena == null: return
	var py: float = float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q))
	arena.step_stage_editor_orbit(delta, _ed_look, _ed_zoom, py)
	_ed_look = Vector2.ZERO; _ed_zoom = 0.0


func handle_stage_editor_input(event: InputEvent, vp: Viewport, arena: ArenaController, hud: HudController) -> bool:
	if not stage_editor_open or stage_editor_session == null or arena == null: return false
	var ev := arena.get_stage_editor_view()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_ESCAPE: close_stage_editor(arena, hud); return true
			if ke.keycode == KEY_Z and stage_editor_session.undo(): sync_stage_editor(arena); return true
			if ke.keycode == KEY_Y and stage_editor_session.redo(): sync_stage_editor(arena); return true
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT: _ed_orbit_held = mb.pressed; return true
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP: _ed_zoom -= 1.0; return true
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN: _ed_zoom += 1.0; return true
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and mb.position.x > 282.0 and mb.position.y > 90.0 and ev != null and cam != null:
			var c: Vector3i = ev.raycast_cursor_cell(cam, mb.position, stage_editor_session, stage_editor_session.brush != StageEditorSessionScript.Brush.ERASE)
			stage_editor_session.paint_at(c); sync_stage_editor(arena); return true
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _ed_orbit_held: _ed_look += mm.relative; return true
		if ev != null and cam != null and mm.position.x > 282.0 and mm.position.y > 90.0:
			var c: Vector3i = ev.raycast_cursor_cell(cam, mm.position, stage_editor_session, stage_editor_session.brush != StageEditorSessionScript.Brush.ERASE)
			stage_editor_session.set_cursor(c)
			ev.set_cursor_visual(c, stage_editor_session.brush, stage_editor_session.x_mirror, stage_editor_session.box_anchor)
	return false


func do_upgrade_bought(sim: GameSim, arena: ArenaController, steam: SteamBridgeScript, id: String, mode: int) -> bool:
	var entry: Dictionary = EconomyCatalogScript.get_entry(id)
	var is_ref: bool = bool(entry.get("is_refinery", false))
	var res: Dictionary = sim.try_buy_refinery(id) if is_ref else sim.try_buy_upgrade(id, mode)
	if not bool(res.get("ok", false)): return false
	if is_ref and int(res.get("total_transmutes", 0)) >= 5 and steam != null: steam.unlock_achievement("ACH_REFINERY_MASTER")
	if steam != null: steam.trigger_rumble(0.22, 0.35, 0.07, 2)
	var is_major: bool = bool(entry.get("is_milestone", false)) or str(entry.get("category", "")) == "crew" or id.begins_with("crew_") or id.begins_with("expand_") or sim.grid_rebuilt
	if is_major and arena != null and arena.audio != null: arena.audio.play_organ_riff()
	if sim.grid_rebuilt and arena != null: arena.setup_from_sim(sim); sim.grid_rebuilt = false
	check_incremental_milestones(sim, steam, true); refresh_shop_drawer(sim)
	poll_ui_unlock_notifications(sim, _hud_ref)
	return true


func do_ascend(sim: GameSim, arena: ArenaController, persistence: PersistenceCoordinatorScript, steam: SteamBridgeScript, is_headless: bool) -> bool:
	if sim != null and sim.economy != null and sim.economy.meta != null:
		sim.economy.meta.record_ascension_run({
			"asc_num": sim.economy.total_ascensions + 1,
			"clear_sec": sim.stage_elapsed_sec,
			"buildings": maxi(1, sim.economy.highest_stage_cleared),
			"max_collapse": sim.economy.collection.largest_collapse_voxels if sim.economy.collection != null else 0,
			"peak_sps": sim.economy.ema_scrap_per_sec,
			"voxels": sim.economy.collection.lifetime_voxels_destroyed if sim.economy.collection != null else 0,
		})
	var res: Dictionary = persistence.ascend_and_persist(sim, steam, is_headless)
	if not bool(res.get("ok", false)): return false
	if sim != null and sim.economy != null and sim.economy.meta != null and sim.economy.meta.crew_roster != null:
		sim.economy.meta.crew_roster.on_ascension_reset()
	if arena != null and arena.audio != null:
		arena.audio.play_organ_riff()
		arena.audio.play_stadium_horn()
	if steam != null: steam.unlock_achievement("ACH_FIRST_ASCENSION"); steam.trigger_blast_rumble(1.0)
	if sim.grid_rebuilt and arena != null: arena.setup_from_sim(sim); sim.grid_rebuilt = false
	refresh_shop_drawer(sim)
	return true


func do_toggle_xray(arena: ArenaController, hud: HudController) -> void:
	if arena == null: return
	var next_on: bool = not arena.is_xray_mode()
	arena.set_xray_mode(next_on)
	if hud != null: hud.trigger_callout("STRUCTURAL X-RAY ON [F5]" if next_on else "STRUCTURAL X-RAY OFF", Color(0.22, 0.92, 1.0), 4, 1.1)


func do_toggle_replay(sim: GameSim, replay_session: ReplaySessionControllerScript, arena: ArenaController, hud: HudController) -> bool:
	if sim == null or replay_session == null: return false
	var res: Dictionary = replay_session.toggle_replay(sim)
	var needs_setup: bool = bool(res.get("needs_arena_setup", false))
	if needs_setup:
		if arena != null: arena.setup_from_sim(sim); sim.grid_rebuilt = false
		refresh_shop_drawer(sim)
	var callout: String = str(res.get("callout", ""))
	if hud != null and not callout.is_empty():
		hud.trigger_callout(callout, Color(0.7, 0.85, 1.0) if str(res.get("action", "")) == "stopped" else Color(1.0, 0.82, 0.24), 4, 1.3)
	return needs_setup


func _save_editor_vox(sn: String) -> Dictionary:
	if stage_editor_session == null: return {"ok": false}
	var r: Dictionary = stage_editor_session.save_to_custom_stages(sn)
	if stage_editor_ui != null:
		stage_editor_ui.set_status(bool(r.get("ok", false)), "Saved %s!" % str(r.get("file_name", "")) if bool(r.get("ok", false)) else str(r.get("error", "Save failed")))
	return r


func _publish_editor_workshop(steam: SteamBridgeScript) -> void:
	if stage_editor_session == null or stage_editor_ui == null: return
	var r: Dictionary = _save_editor_vox(stage_editor_session.stage_name)
	if not bool(r.get("ok", false)): return
	if steam != null:
		var pr: Dictionary = steam.publish_workshop_stage(str(r.get("path", "")), stage_editor_session.stage_name, "Created in Voxel Slugger 3D Stage Editor")
		stage_editor_ui.set_status(bool(pr.get("ok", true)), str(pr.get("message", "Saved to user://custom_stages/ for Steam Workshop!")))
	else:
		stage_editor_ui.set_status(true, "Saved %s to user://custom_stages/!" % str(r.get("file_name", "")))


static func handle_photo_input(event: InputEvent, look_delta: Vector2) -> Dictionary:
	if event is InputEventMouseMotion:
		return {"look": look_delta + (event as InputEventMouseMotion).relative, "action": "none"}
	if event is InputEventKey:
		var pke := event as InputEventKey
		if pke.pressed and not pke.echo:
			if pke.keycode == KEY_P or pke.keycode == KEY_ESCAPE: return {"look": look_delta, "action": "exit"}
			if pke.keycode == KEY_F12 or pke.keycode == KEY_SPACE: return {"look": look_delta, "action": "shot"}
	elif event.is_action_pressed("ui_cancel"):
		return {"look": look_delta, "action": "exit"}
	return {"look": look_delta, "action": "none"}


static func handle_clubhouse_3d_input(event: InputEvent, look_delta: Vector2) -> Dictionary:
	if event is InputEventMouseMotion:
		return {"look": look_delta + (event as InputEventMouseMotion).relative, "action": "none"}
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT: return {"look": look_delta, "action": "swing"}
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_ESCAPE: return {"look": look_delta, "action": "exit"}
			if ke.keycode == KEY_SPACE: return {"look": look_delta, "action": "swing"}
	elif event.is_action_pressed("ui_cancel"):
		return {"look": look_delta, "action": "exit"}
	return {"look": look_delta, "action": "none"}


func on_panel_closed(is_shop: bool, sim: GameSim, hud: HudController, arena: ArenaController, paused: bool) -> void:
	sync_command_deck(sim, paused)
	if hud != null:
		if is_shop: hud.set_shop_open_state(false)
		hud.set_focus_blocked(paused or is_modal_panel_open())
	if is_shop and arena != null:
		arena.set_shop_open(false)


func sync_pause_ui(paused: bool, sim: GameSim, hud: HudController) -> void:
	sync_command_deck(sim, paused)
	if hud != null:
		hud.visible = not paused
		hud.set_focus_blocked(paused or is_modal_panel_open())
	if settings_menu != null:
		if paused:
			if sim != null and sim.economy != null:
				settings_menu.set_hide_contract_offers(sim.economy.hide_contract_offers)
			settings_menu.open_menu(sim)
		else:
			settings_menu.close_menu()


func apply_loaded_m4_settings(sim: GameSim, cfg_v: Variant) -> void:
	if sim == null or sim.economy == null or not (cfg_v is Dictionary): return
	var cfg: Dictionary = cfg_v as Dictionary
	if cfg.is_empty(): return
	if cfg.has("damage_number_density"): sim.economy.damage_number_density = clampi(int(cfg["damage_number_density"]), 0, 2)
	if cfg.has("camera_shake_scale"): sim.economy.camera_shake_scale = clampf(float(cfg["camera_shake_scale"]), 0.0, 1.0)
	if cfg.has("colorblind_mode"): sim.economy.colorblind_mode = bool(cfg["colorblind_mode"])
	if cfg.has("cinematics_enabled"): sim.economy.cinematics_enabled = bool(cfg["cinematics_enabled"])


func apply_m4_economy_settings(sim: GameSim, hud: HudController, arena: ArenaController) -> void:
	if sim == null or sim.economy == null: return
	var econ := sim.economy
	if hud != null:
		hud.set_popup_density(econ.damage_number_density)
		hud.set_colorblind_mode(econ.colorblind_mode)
	if arena != null:
		arena.set_camera_shake_scale(econ.camera_shake_scale)
		arena.set_cinematics_enabled(econ.cinematics_enabled)
		arena.set_colorblind_mode(econ.colorblind_mode)
		arena.set_cosmetic_trail(econ.cosmetic_trail_id)
	if settings_menu != null:
		settings_menu.sync_m4_economy(econ)


func set_hide_contract_offers(sim: GameSim, hidden: bool) -> bool:
	if sim == null or sim.economy == null: return false
	sim.economy.hide_contract_offers = hidden
	if sim.contracts != null:
		sim.contracts.configure_flags(sim.economy.contracts_enabled, hidden)
	return true


func set_damage_density(sim: GameSim, hud: HudController, density: int) -> bool:
	if sim == null or sim.economy == null: return false
	sim.economy.damage_number_density = clampi(density, 0, 2)
	if hud != null: hud.set_popup_density(sim.economy.damage_number_density)
	return true


func set_camera_shake(sim: GameSim, arena: ArenaController, scale: float) -> bool:
	if sim == null or sim.economy == null: return false
	sim.economy.camera_shake_scale = clampf(scale, 0.0, 1.0)
	if arena != null: arena.set_camera_shake_scale(sim.economy.camera_shake_scale)
	return true


func set_colorblind(sim: GameSim, hud: HudController, arena: ArenaController, enabled: bool) -> bool:
	if sim == null or sim.economy == null: return false
	sim.economy.colorblind_mode = enabled
	if hud != null: hud.set_colorblind_mode(enabled)
	if arena != null: arena.set_colorblind_mode(enabled)
	return true


func set_cinematics(sim: GameSim, arena: ArenaController, enabled: bool) -> bool:
	if sim == null or sim.economy == null: return false
	sim.economy.cinematics_enabled = enabled
	if arena != null: arena.set_cinematics_enabled(enabled)
	return true


func set_cosmetic_trail(sim: GameSim, arena: ArenaController, trail_id: String) -> bool:
	if sim == null or sim.economy == null or not sim.economy.set_cosmetic_trail(trail_id):
		return false
	if arena != null: arena.set_cosmetic_trail(trail_id)
	if settings_menu != null: settings_menu.sync_m4_economy(sim.economy)
	return true


func handle_save_export(sim: GameSim, persistence: PersistenceCoordinatorScript, is_headless: bool) -> void:
	if sim == null or settings_menu == null or persistence == null: return
	var encoded: String = persistence.export_save(sim)
	if encoded.is_empty():
		settings_menu.set_import_status(false, "Export failed: unable to encode save state.")
		return
	if not is_headless:
		DisplayServer.clipboard_set(encoded)
	settings_menu.set_export_result(encoded)


func handle_save_import(
	sim: GameSim,
	hud: HudController,
	arena: ArenaController,
	persistence: PersistenceCoordinatorScript,
	steam_bridge: SteamBridgeScript,
	encoded: String
) -> bool:
	if sim == null or settings_menu == null or persistence == null: return false
	var res: Dictionary = persistence.import_save(sim, steam_bridge, encoded)
	if not bool(res.get("ok", false)):
		settings_menu.set_import_status(false, "Import rejected (%s). Existing save preserved." % str(res.get("reason", "error")))
		return false
	apply_loaded_m4_settings(sim, res.get("settings", {}))
	apply_m4_economy_settings(sim, hud, arena)
	if hud != null: hud.set_daily_status(false)
	settings_menu.set_import_status(true, "Import complete! Previous save backed up to .bak1.")
	return true


func handle_contract_input(hud: HudController, is_joypad: bool, code: int) -> Dictionary:
	var card := hud.get_contract_card() if hud != null else null
	if card == null or not card.has_active_offer():
		return {"handled": false}
	if not is_joypad:
		if code == KEY_C: return {"handled": true, "action": "accept", "id": card.get_selected_offer_id()}
		if code == KEY_V: return {"handled": true, "action": "skip"}
		if code == KEY_X: card.cycle_offer_selection(1); return {"handled": true, "action": "cycle"}
	else:
		if code == JOY_BUTTON_DPAD_UP: return {"handled": true, "action": "accept", "id": card.get_selected_offer_id()}
		if code == JOY_BUTTON_DPAD_DOWN: return {"handled": true, "action": "skip"}
		if code == JOY_BUTTON_DPAD_LEFT: card.cycle_offer_selection(-1); return {"handled": true, "action": "cycle"}
		if code == JOY_BUTTON_DPAD_RIGHT: card.cycle_offer_selection(1); return {"handled": true, "action": "cycle"}
	return {"handled": false}


static func bind_menu_controls() -> void:
	var bindings := {
		"ui_accept": JOY_BUTTON_A, "ui_cancel": JOY_BUTTON_B,
		"ui_left": JOY_BUTTON_DPAD_LEFT, "ui_right": JOY_BUTTON_DPAD_RIGHT,
		"ui_up": JOY_BUTTON_DPAD_UP, "ui_down": JOY_BUTTON_DPAD_DOWN,
	}
	for action: String in bindings:
		var button := InputEventJoypadButton.new()
		button.device = -1
		button.button_index = bindings[action]
		if not InputMap.action_has_event(action, button):
			InputMap.action_add_event(action, button)


static func save_photo_screenshot(vp: Viewport, hud: HudController, is_headless: bool) -> void:
	if is_headless or vp == null: return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://screenshots"))
	var out_path := "user://screenshots/voxel_slugger_%d.png" % int(Time.get_unix_time_from_system())
	var tex: ViewportTexture = vp.get_texture()
	if tex != null:
		var img: Image = tex.get_image()
		if img != null and img.save_png(out_path) == OK and hud != null:
			hud.set_photo_mode(true, "SAVED %s  ·  P/Esc Exit" % out_path)


static func check_incremental_milestones(sim: GameSim, steam: SteamBridgeScript, can_persist: bool) -> void:
	if sim == null or sim.economy == null or steam == null or not can_persist: return
	var econ := sim.economy
	if econ.get_total_crew_count() >= 1: steam.unlock_achievement("ACH_FIRST_HIRE")
	if sim.active_ball_count >= 10 or econ.cached_max_balls >= 10: steam.unlock_achievement("ACH_TEN_BALLS")
	if econ.lifetime_scrap >= 1000000.0: steam.unlock_achievement("ACH_MILLION_SCRAP")
	if econ.lifetime_scrap >= 1000000000.0: steam.unlock_achievement("ACH_BILLION_SCRAP")


static func sync_high_score(sim: GameSim, steam: SteamBridgeScript, score: int, submit_lb: bool) -> void:
	if sim != null: sim.high_score = maxi(sim.high_score, score)
	if steam == null: return
	steam.save_high_score(score)
	if submit_lb: steam.submit_score(score)


static func _dispatch_spectacle_event(ev: Dictionary, steam: SteamBridgeScript, aud: Variant = null) -> bool:
	match str(ev.get("type", "")):
		"building_milestone_reached":
			if aud != null: aud.play_contract_progress()
			if steam != null: steam.trigger_rumble(0.30, 0.52, 0.12, 2)
			return true
		"training_derby_complete":
			if aud != null: aud.play_organ_riff()
			if steam != null: steam.trigger_blast_rumble(0.85)
			return true
		"combo_tier_reached":
			if steam != null:
				var t: int = clampi(int(ev.get("tier", 1)), 1, 5)
				steam.trigger_rumble(0.30 + 0.08 * float(t), 0.50 + 0.10 * float(t), 0.12 + 0.02 * float(t), mini(4, 2 + int(t / 2)))
			return true
		"golden_opportunity_claimed":
			if steam != null: steam.trigger_rumble(0.42, 0.76, 0.16, 3)
			return true
		"stadium_demolition_event":
			if steam != null: steam.trigger_blast_rumble(1.0)
			return true
		"last_core_homing_active":
			if steam != null: steam.trigger_rumble(0.28, 0.48, 0.12, 2)
			return true
		"loaner_crew_deployed":
			if steam != null: steam.trigger_rumble(0.24, 0.44, 0.12, 2)
			return true
		"projectile_synergy":
			if steam != null:
				var sid: String = str(ev.get("synergy_id", ""))
				var sph: String = str(ev.get("phase", ""))
				if (sid == "SINGULARITY_DETONATION" and sph != "implode") or bool(ev.get("newly_discovered", false)):
					steam.trigger_blast_rumble(0.95)
				elif sph == "implode":
					steam.trigger_rumble(0.28, 0.45, 0.22, 2)
				else:
					steam.trigger_rumble(0.45, 0.78, 0.16, 3)
			return true
	return false


static func dispatch_sim_events(
	events: Array[Dictionary],
	sim: GameSim,
	arena: ArenaController,
	steam: SteamBridgeScript,
	can_persist: bool
) -> bool:
	var aud := arena.audio if arena != null else null
	var wants_save: bool = false
	for ev: Dictionary in events:
		if _dispatch_spectacle_event(ev, steam, aud):
			continue
		match str(ev.get("type", "")):
			"bat_hit":
				var g: int = int(ev.get("grade", 0))
				if bool(ev.get("meteor", false)):
					if steam != null: steam.trigger_rumble(0.70, 1.0, 0.24, 4); steam.unlock_achievement("ACH_METEOR_STRIKE"); steam.unlock_achievement("ACH_FIRST_SWEET_SPOT")
				elif g == VoxelTypes.HitGrade.SWEET_SPOT:
					if steam != null: steam.trigger_rumble(0.45, 0.85, 0.16, 3); steam.unlock_achievement("ACH_FIRST_SWEET_SPOT")
				elif g == VoxelTypes.HitGrade.GOOD:
					if steam != null: steam.trigger_rumble(0.25, 0.45, 0.09, 2)
				elif g == VoxelTypes.HitGrade.BUNT:
					if steam != null: steam.trigger_rumble(0.18, 0.12, 0.06, 1)
				else:
					if steam != null: steam.trigger_rumble(0.20, 0.25, 0.07, 1)
			"brick_break":
				if steam != null and int(ev.get("combo", 0)) >= 25: steam.unlock_achievement("ACH_COMBO_25")
				if steam != null and int(ev.get("kind", 0)) == VoxelTypes.BrickKind.CORE: steam.trigger_rumble(0.45, 0.72, 0.16, 3)
			"reaction":
				if steam != null: steam.unlock_achievement("ACH_FIRST_REACTION"); steam.trigger_blast_rumble(0.85)
			"collapse":
				if steam != null and int(ev.get("count", ev.get("voxel_count", 0))) >= 12:
					steam.unlock_achievement("ACH_TOWER_COLLAPSE"); steam.trigger_blast_rumble(0.95)
			"golden_pinata_smashed":
				if steam != null: steam.unlock_achievement("ACH_GOLDEN_METEOR"); steam.trigger_blast_rumble(0.95)
			"orbital_strike":
				if steam != null: steam.unlock_achievement("ACH_ORBITAL_STRIKE"); steam.trigger_blast_rumble(1.0)
			"stage_expand":
				if aud != null: aud.play_organ_riff()
				if steam != null: steam.trigger_blast_rumble(0.80)
				wants_save = true
			"ascension":
				if aud != null: aud.play_organ_riff()
				if steam != null: steam.unlock_achievement("ACH_FIRST_ASCENSION")
				wants_save = true
			"currency_unlocked":
				var cid: String = str(ev.get("currency", ""))
				if aud != null: aud.play_currency_unlock(cid)
				if steam != null:
					steam.trigger_rumble(0.45, 0.72, 0.18, 3)
					if cid == "essence": steam.unlock_achievement("ACH_UNLOCK_ESSENCE")
					elif cid == "relics": steam.unlock_achievement("ACH_UNLOCK_RELICS")
				wants_save = true
			"refinery_transmute":
				if aud != null: aud.play_refinery_transmute()
				if steam != null and sim != null and sim.economy != null and sim.economy.total_refinery_transmutes >= 5:
					steam.unlock_achievement("ACH_REFINERY_MASTER")
				wants_save = true
			"turret_frozen":
				if steam != null: steam.unlock_achievement("ACH_FROST_TURRET"); steam.trigger_rumble(0.32, 0.55, 0.14, 2)
			"prism_split":
				if steam != null: steam.unlock_achievement("ACH_MULTIBALL"); steam.trigger_rumble(0.38, 0.50, 0.12, 2)
			"hazard_parried":
				if steam != null: steam.unlock_achievement("ACH_PARRY_FIREBALL"); steam.trigger_rumble(0.62, 0.90, 0.18, 4)
			"daily_challenge_complete":
				if steam != null:
					steam.submit_daily_leaderboard_score(str(ev.get("leaderboard_name", "")), int(ev.get("score", 0)), int(round(float(ev.get("clear_sec", 0.0)) * 1000.0)))
					steam.trigger_rumble(0.65, 0.95, 0.25, 4)
			"combo_break":
				if aud != null: aud.play_combo_break()
			"echo_clone_deployed":
				if aud != null: aud.play_echo_clone_deploy()
				if steam != null: steam.trigger_rumble(0.24, 0.42, 0.08, 2)
			"contract_offered":
				if aud != null: aud.play_contract_offer()
			"contract_accepted":
				if aud != null: aud.play_contract_accept()
			"contract_progress", "contract_completed":
				if aud != null: aud.play_contract_progress()
				if steam != null: steam.trigger_rumble(0.32, 0.56, 0.12, 2)
			"contract_settled":
				if aud != null: aud.play_contract_complete()
				if steam != null: steam.trigger_rumble(0.48, 0.78, 0.18, 3)
				wants_save = true
			"explosion":
				if steam != null: steam.trigger_blast_rumble(0.90)
			"final_core_shatter":
				if steam != null: steam.trigger_blast_rumble(0.92)
			"boss_phase_shift":
				if steam != null: steam.trigger_blast_rumble(0.85)
			"boss_defeated":
				if steam != null: steam.trigger_blast_rumble(1.0)
				wants_save = true
			"earthquake_tremor":
				if steam != null: steam.trigger_blast_rumble(0.65)
			"equipment_dropped":
				if steam != null: steam.trigger_blast_rumble(0.90)
				wants_save = true
			"tier_evolved":
				if steam != null: steam.trigger_rumble(0.45, 0.72, 0.16, 3)
			"resonance_shatter":
				if steam != null: steam.trigger_blast_rumble(0.75)
			"parachute_crate_collected":
				if steam != null: steam.trigger_rumble(0.32, 0.56, 0.12, 2)
			"character_unlocked":
				if steam != null: steam.trigger_rumble(0.48, 0.85, 0.20, 3)
				wants_save = true
			"rocket_tank_launch":
				if steam != null: steam.trigger_rumble(0.32, 0.55, 0.14, 2)
			"rocket_tank_detonate":
				if steam != null: steam.trigger_blast_rumble(0.95)
			"crane_cable_snap":
				if steam != null: steam.trigger_rumble(0.42, 0.70, 0.16, 3)
			"crane_pendulum_smash":
				if steam != null: steam.trigger_blast_rumble(0.88)
			"conduit_surge":
				if steam != null: steam.trigger_blast_rumble(0.76)
			"collapse_crush":
				if steam != null: steam.trigger_blast_rumble(0.92)
			"rotor_detach":
				if steam != null: steam.trigger_rumble(0.45, 0.72, 0.14, 3)
			"rotor_crash":
				if steam != null: steam.trigger_blast_rumble(0.75)
			"finisher_armed":
				if steam != null: steam.trigger_rumble(0.35, 0.55, 0.14, 3)
			"demolition_finisher_triggered":
				if steam != null: steam.trigger_blast_rumble(1.0)
			"void_devourer_echo":
				if steam != null: steam.trigger_blast_rumble(0.84)
			"mastery_trial_complete":
				if steam != null: steam.trigger_blast_rumble(0.95)
				wants_save = true
			"mastery_trial_failed":
				if steam != null: steam.trigger_rumble(0.35, 0.55, 0.16, 3)
			"stage_clear":
				if can_persist:
					if steam != null and int(ev.get("stage_index", sim.stage_index)) == 0: steam.unlock_achievement("ACH_STAGE_CLEAR_1")
					sync_high_score(sim, steam, sim.score, false)
					wants_save = true
			"game_over":
				if can_persist: sync_high_score(sim, steam, sim.score, true); wants_save = true
			"victory":
				if can_persist:
					if steam != null: steam.unlock_achievement("ACH_CAMPAIGN_CLEAR")
					sync_high_score(sim, steam, sim.score, true)
					wants_save = true
	return wants_save
