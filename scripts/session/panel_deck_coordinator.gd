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
const CommandDeckBarScript := preload("res://scripts/ui/command_deck_bar.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const SettingsManagerScript := preload("res://scripts/steam/settings_manager.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")
const PersistenceCoordinatorScript := preload("res://scripts/session/persistence_coordinator.gd")

const SHOP_DRAWER_SCENE_PATH := "res://scenes/ui/shop_drawer.tscn"
const SETTINGS_SCENE_PATH := "res://scenes/ui/settings_menu.tscn"

var shop_drawer: ShopDrawerScript
var foreman_report: ForemanReportScript
var evolution_panel: EvolutionPanelScript
var prestige_panel: PrestigeTreePanelScript
var museum_panel: MuseumPanelScript
var trials_panel: TrialsPanelScript
var command_deck: CommandDeckBarScript
var settings_menu: SettingsMenu


func mount_panels(parent: Node) -> void:
	shop_drawer = _mount_scene(parent, "ShopDrawer", SHOP_DRAWER_SCENE_PATH) as ShopDrawerScript
	settings_menu = _mount_scene(parent, "SettingsMenu", SETTINGS_SCENE_PATH) as SettingsMenu
	foreman_report = _mount_script_node(parent, "ForemanReport", ForemanReportScript) as ForemanReportScript
	evolution_panel = _mount_script_node(parent, "EvolutionPanel", EvolutionPanelScript) as EvolutionPanelScript
	prestige_panel = _mount_script_node(parent, "PrestigeTreePanel", PrestigeTreePanelScript) as PrestigeTreePanelScript
	museum_panel = _mount_script_node(parent, "MuseumPanel", MuseumPanelScript) as MuseumPanelScript
	trials_panel = _mount_script_node(parent, "TrialsPanel", TrialsPanelScript) as TrialsPanelScript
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
		hud.play_requested.connect(Callable(main_node, "_on_play_requested"))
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
		museum_panel.character_unlock_requested.connect(Callable(main_node, "_on_character_unlock_requested"))
		museum_panel.character_select_requested.connect(Callable(main_node, "_on_character_select_requested"))
		museum_panel.closed.connect(Callable(main_node, "_on_modal_panel_closed"))
	if trials_panel != null:
		trials_panel.trial_start_requested.connect(Callable(main_node, "_on_trial_start_requested"))
		trials_panel.trial_exit_requested.connect(Callable(main_node, "_on_trial_exit_requested"))
		trials_panel.clubhouse_3d_requested.connect(Callable(main_node, "_on_clubhouse_3d_requested"))
		trials_panel.closed.connect(Callable(main_node, "_on_modal_panel_closed"))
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


func is_shop_open() -> bool: return shop_drawer != null and shop_drawer.is_open()
func is_foreman_open() -> bool: return foreman_report != null and foreman_report.is_open()
func is_evolution_open() -> bool: return evolution_panel != null and evolution_panel.is_open()
func is_prestige_open() -> bool: return prestige_panel != null and prestige_panel.is_open()
func is_museum_open() -> bool: return museum_panel != null and museum_panel.is_open()
func is_trials_open() -> bool: return trials_panel != null and trials_panel.is_open()
func is_modal_panel_open() -> bool: return is_foreman_open() or is_evolution_open() or is_prestige_open() or is_museum_open() or is_trials_open()
func is_any_panel_open() -> bool: return is_shop_open() or is_modal_panel_open()


func get_active_panel_id() -> String:
	if is_shop_open(): return "shop"
	if is_foreman_open(): return "foreman"
	if is_evolution_open(): return "evolve"
	if is_prestige_open(): return "prestige"
	if is_museum_open(): return "museum"
	if is_trials_open(): return "trials"
	return ""


func sync_command_deck(sim: GameSim, paused: bool) -> void:
	if command_deck == null:
		return
	command_deck.sync_state("" if paused else get_active_panel_id(), sim.economy if sim != null else null)


func handle_deck_gamepad_input(event: InputEvent, paused: bool) -> bool:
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
	if arena != null and arena.audio != null: arena.audio.play_evolution_unlock()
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
	if arena != null and arena.audio != null: arena.audio.play_evolution_unlock()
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
				if steam != null: steam.trigger_blast_rumble(0.80)
				wants_save = true
			"ascension":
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
