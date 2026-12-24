class_name MainController
extends Node

## Top-level game orchestrator connecting GameSim (120 Hz), ArenaController (3D over-the-shoulder
## view), HudController (Incremental HUD + FloatingPopups), ShopDrawer (non-pausing live shop),
## SettingsMenu, SaveManager (autosave + offline progress), SettingsManager, and SteamBridge.

const SaveManagerScript := preload("res://scripts/incremental/save_manager.gd")
const ShopDrawerScript := preload("res://scripts/ui/shop_drawer.gd")
const ForemanReportScript := preload("res://scripts/ui/foreman_report.gd")
const EvolutionPanelScript := preload("res://scripts/ui/evolution_panel.gd")
const PrestigeTreePanelScript := preload("res://scripts/ui/prestige_tree_panel.gd")
const MuseumPanelScript := preload("res://scripts/ui/museum_panel.gd")
const CommandDeckBarScript := preload("res://scripts/ui/command_deck_bar.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const SettingsManagerScript := preload("res://scripts/steam/settings_manager.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")

const ARENA_SCENE_PATH := "res://scenes/arena.tscn"
const HUD_SCENE_PATH := "res://scenes/ui/hud.tscn"
const SHOP_DRAWER_SCENE_PATH := "res://scenes/ui/shop_drawer.tscn"
const SETTINGS_SCENE_PATH := "res://scenes/ui/settings_menu.tscn"

const GAMEPAD_DEADZONE := 0.18
const PHASE_INPUT_LOCK := 0.24
const AUTOSAVE_INTERVAL := 15.0
const AIM_YAW_MAX_RAD := 0.9599310886  # 55 deg
const AIM_PITCH_MIN_RAD := -0.4886921906 # -28 deg
const AIM_PITCH_MAX_RAD := 0.7330382858  # +42 deg

var sim: GameSim
var arena: ArenaController
var hud: HudController
var shop_drawer: ShopDrawerScript
var foreman_report: ForemanReportScript
var evolution_panel: EvolutionPanelScript
var prestige_panel: PrestigeTreePanelScript
var museum_panel: MuseumPanelScript
var command_deck: CommandDeckBarScript
var settings_menu: SettingsMenu

var _paused: bool = false
var _pause_synced: bool = false
var _is_headless: bool = false
var _mouse_captured: bool = false
var _charge_held: bool = false
var _last_charge_tier: int = 0
var _autosave_timer: float = 0.0
var _has_loaded_save: bool = false
var _pending_offline_sec: float = 0.0
var _pending_offline_scrap: float = 0.0
var _pending_offline_breakdown: Dictionary = {}

var _aim_yaw: float = 0.0
var _aim_pitch: float = 0.08
var _look_sensitivity: float = 0.0028
var _gamepad_look_speed: float = 2.6
var _invert_y: bool = false

var _pending_events: Array[Dictionary] = []
var _input_lock_timer: float = 0.0
var _last_phase: int = -1

var _settings_mgr: SettingsManagerScript = null
var _steam_bridge: SteamBridgeScript = null
var _has_bunt_action: bool = false
var _has_move_actions: bool = false
var _has_shop_action: bool = false
var _photo_mode: bool = false
var _photo_look_delta: Vector2 = Vector2.ZERO
var _last_recording: Dictionary = {}


func _bind_menu_controls() -> void:
	var bindings := {
		"ui_accept": JOY_BUTTON_A, "ui_cancel": JOY_BUTTON_B,
		"ui_left": JOY_BUTTON_DPAD_LEFT, "ui_right": JOY_BUTTON_DPAD_RIGHT,
		"ui_up": JOY_BUTTON_DPAD_UP, "ui_down": JOY_BUTTON_DPAD_DOWN
	}
	for action: String in bindings:
		var button := InputEventJoypadButton.new()
		button.device = -1
		button.button_index = bindings[action]
		if not InputMap.action_has_event(action, button):
			InputMap.action_add_event(action, button)


func _ready() -> void:
	_bind_menu_controls()
	_is_headless = (DisplayServer.get_name() == "headless")
	_settings_mgr = get_node_or_null("/root/SettingsManager") as SettingsManagerScript
	_steam_bridge = get_node_or_null("/root/SteamBridge") as SteamBridgeScript
	_has_bunt_action = InputMap.has_action("bunt")
	_has_shop_action = InputMap.has_action("toggle_shop")
	_has_move_actions = (
		InputMap.has_action("move_left")
		and InputMap.has_action("move_right")
		and InputMap.has_action("move_forward")
		and InputMap.has_action("move_back")
	)

	sim = GameSim.new()
	sim.high_score = _steam_load_high_score()

	# Restore persisted Incremental Demolition save & compute F1 Offline Progress (desktop/Deck)
	if not _is_headless:
		var load_res: Dictionary = SaveManagerScript.load_game(sim, _get_steam_bridge(), false)
		_has_loaded_save = bool(load_res.get("loaded", false))
		_apply_loaded_m4_settings(load_res.get("settings", {}))
		_pending_offline_sec = float(load_res.get("offline_seconds", 0.0))
		if _pending_offline_sec > 0.0:
			var away_rep: Dictionary = sim.apply_offline_progress_with_report(_pending_offline_sec)
			_pending_offline_scrap = float(away_rep.get("total_scrap", 0.0))
			_pending_offline_breakdown = away_rep

	arena = get_node_or_null("Arena") as ArenaController
	if arena == null:
		var arena_ps := load(ARENA_SCENE_PATH) as PackedScene
		if arena_ps != null:
			arena = arena_ps.instantiate() as ArenaController
			arena.name = "Arena"
			add_child(arena)

	hud = get_node_or_null("Hud") as HudController
	if hud == null:
		var hud_ps := load(HUD_SCENE_PATH) as PackedScene
		if hud_ps != null:
			hud = hud_ps.instantiate() as HudController
			hud.name = "Hud"
			add_child(hud)

	shop_drawer = get_node_or_null("ShopDrawer") as ShopDrawerScript
	if shop_drawer == null:
		var shop_ps := load(SHOP_DRAWER_SCENE_PATH) as PackedScene
		if shop_ps != null:
			shop_drawer = shop_ps.instantiate() as ShopDrawerScript
			shop_drawer.name = "ShopDrawer"
			add_child(shop_drawer)

	settings_menu = get_node_or_null("SettingsMenu") as SettingsMenu
	if settings_menu == null:
		var settings_ps := load(SETTINGS_SCENE_PATH) as PackedScene
		if settings_ps != null:
			settings_menu = settings_ps.instantiate() as SettingsMenu
			settings_menu.name = "SettingsMenu"
			add_child(settings_menu)

	foreman_report = get_node_or_null("ForemanReport") as ForemanReportScript
	if foreman_report == null:
		foreman_report = ForemanReportScript.new()
		foreman_report.name = "ForemanReport"
		add_child(foreman_report)

	evolution_panel = get_node_or_null("EvolutionPanel") as EvolutionPanelScript
	if evolution_panel == null:
		evolution_panel = EvolutionPanelScript.new()
		evolution_panel.name = "EvolutionPanel"
		add_child(evolution_panel)

	prestige_panel = get_node_or_null("PrestigeTreePanel") as PrestigeTreePanelScript
	if prestige_panel == null:
		prestige_panel = PrestigeTreePanelScript.new()
		prestige_panel.name = "PrestigeTreePanel"
		add_child(prestige_panel)

	museum_panel = get_node_or_null("MuseumPanel") as MuseumPanelScript
	if museum_panel == null:
		museum_panel = MuseumPanelScript.new()
		museum_panel.name = "MuseumPanel"
		add_child(museum_panel)

	command_deck = get_node_or_null("CommandDeckBar") as CommandDeckBarScript
	if command_deck == null:
		command_deck = CommandDeckBarScript.new()
		command_deck.name = "CommandDeckBar"
		add_child(command_deck)

	_connect_signals()
	_apply_m4_economy_settings()
	if foreman_report != null and not sim.last_away_report.is_empty():
		foreman_report.set_away_report(sim.last_away_report)

	# Apply current graphics, tempo & camera look settings & warm up shaders before first gameplay frame
	var settings_node := _get_settings_manager()
	if settings_node != null:
		var cfg: Dictionary = settings_node.get_settings()
		_apply_look_settings(cfg)
		sim.set_tempo_preset(int(cfg.get("gameplay_tempo", VoxelTypes.TempoPreset.BALANCED)))
		arena.apply_graphics_settings(cfg)
		if arena.audio != null:
			arena.audio.set_music_volume_linear(float(cfg.get("music_vol", 0.65)))
	arena.warm_up_shaders()

	# Populate backdrop behind the Title screen if grid is empty (O(1) check)
	if sim.phase == VoxelTypes.GamePhase.TITLE and sim.grid != null:
		if sim.grid.solid_count == 0:
			if _has_loaded_save:
				sim.sync_after_load()
			else:
				sim.load_incremental_stage(0, 0, 1, false)
			sim.phase = VoxelTypes.GamePhase.TITLE
			sim.grid_rebuilt = false

	_aim_yaw = 0.0
	_aim_pitch = 0.08
	_push_aim_to_sim()
	arena.setup_from_sim(sim)
	sim.grid_rebuilt = false
	_last_phase = sim.phase
	_update_mouse_capture()
	hud.update_from_sim(sim, [])
	_refresh_shop_drawer()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_incremental_state()


func _exit_tree() -> void:
	if not _is_headless and _mouse_captured:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_mouse_captured = false


func _connect_signals() -> void:
	if hud != null:
		hud.play_requested.connect(_on_play_requested)
		hud.daily_challenge_requested.connect(_start_daily_challenge)
		hud.exit_daily_requested.connect(_exit_daily_challenge)
		hud.photo_screenshot_requested.connect(_save_photo_screenshot)
		hud.photo_exit_requested.connect(func() -> void: _set_photo_mode(false))
		hud.next_stage_requested.connect(_on_next_stage_requested)
		hud.restart_requested.connect(_on_restart_requested)
		hud.settings_requested.connect(_on_toggle_pause)
		hud.guide_requested.connect(_open_guide)
		hud.shop_requested.connect(_toggle_shop)
		hud.foreman_report_requested.connect(_toggle_foreman_report)
		hud.contract_accept_requested.connect(_on_contract_accept)
		hud.contract_skip_requested.connect(_on_contract_skip)

	if shop_drawer != null:
		shop_drawer.upgrade_bought.connect(_on_upgrade_bought)
		shop_drawer.ascend_requested.connect(_on_ascend_requested)
		shop_drawer.farm_tier_toggled.connect(_on_farm_tier_toggled)
		shop_drawer.evolution_panel_requested.connect(_toggle_evolution_panel)
		shop_drawer.prestige_panel_requested.connect(_toggle_prestige_panel)
		shop_drawer.museum_panel_requested.connect(_toggle_museum_panel)
		shop_drawer.closed.connect(_on_shop_closed)

	if foreman_report != null:
		foreman_report.closed.connect(_on_foreman_closed)

	if evolution_panel != null:
		evolution_panel.evolution_unlock_requested.connect(_on_evolution_unlock_requested)
		evolution_panel.evolution_select_requested.connect(_on_evolution_select_requested)
		evolution_panel.closed.connect(_on_evolution_closed)

	if prestige_panel != null:
		prestige_panel.prestige_node_buy_requested.connect(_on_prestige_node_buy_requested)
		prestige_panel.prestige_respec_requested.connect(_on_prestige_respec_requested)
		prestige_panel.foreman_config_changed.connect(_on_foreman_config_changed)
		prestige_panel.closed.connect(_on_prestige_closed)

	if museum_panel != null:
		museum_panel.equip_item_requested.connect(_on_equip_item_requested)
		museum_panel.unequip_slot_requested.connect(_on_unequip_slot_requested)
		museum_panel.play_sample_vox_requested.connect(_on_play_sample_vox_requested)
		museum_panel.play_custom_vox_path_requested.connect(_on_play_custom_vox_path_requested)
		museum_panel.closed.connect(_on_museum_closed)

	if command_deck != null:
		command_deck.panel_selected.connect(_open_panel_by_id)

	if settings_menu != null:
		settings_menu.resume_requested.connect(_on_resume_requested)
		settings_menu.restart_requested.connect(_on_restart_requested)
		settings_menu.quit_requested.connect(_on_quit_requested)
		settings_menu.hide_contract_offers_toggled.connect(_on_hide_contract_offers_toggled)
		settings_menu.damage_density_changed.connect(_on_damage_density_changed)
		settings_menu.camera_shake_changed.connect(_on_camera_shake_changed)
		settings_menu.colorblind_toggled.connect(_on_colorblind_toggled)
		settings_menu.cinematics_toggled.connect(_on_cinematics_toggled)
		settings_menu.cosmetic_trail_selected.connect(_on_cosmetic_trail_selected)
		settings_menu.save_export_requested.connect(_on_save_export_requested)
		settings_menu.save_import_confirmed.connect(_on_save_import_confirmed)
		if sim != null and "economy" in sim and sim.get("economy") != null:
			settings_menu.sync_m4_economy(sim.get("economy"))

	var settings_node := _get_settings_manager()
	if settings_node != null and settings_node.has_signal("settings_changed"):
		var cb_cfg := Callable(self, "_on_settings_changed")
		if not settings_node.is_connected("settings_changed", cb_cfg):
			settings_node.connect("settings_changed", cb_cfg)

	var steam_node := _get_steam_bridge()
	if steam_node != null and steam_node.has_signal("achievement_unlocked"):
		var cb_ach := Callable(self, "_on_achievement_unlocked")
		if not steam_node.is_connected("achievement_unlocked", cb_ach):
			steam_node.connect("achievement_unlocked", cb_ach)


func _input(event: InputEvent) -> void:
	if _photo_mode:
		if event is InputEventMouseMotion:
			_photo_look_delta += (event as InputEventMouseMotion).relative
		elif event is InputEventKey:
			var pke := event as InputEventKey
			if pke.pressed and not pke.echo:
				if pke.keycode == KEY_P or pke.keycode == KEY_ESCAPE:
					_set_photo_mode(false)
					get_viewport().set_input_as_handled()
					return
				elif pke.keycode == KEY_F12 or pke.keycode == KEY_SPACE:
					_save_photo_screenshot()
					get_viewport().set_input_as_handled()
					return
		elif event.is_action_pressed("ui_cancel"):
			_set_photo_mode(false)
			get_viewport().set_input_as_handled()
			return
		return
	if (_paused or _is_any_panel_open()) and event.is_action_pressed("ui_cancel"):
		if _is_museum_open():
			museum_panel.close_panel()
		elif _is_prestige_open():
			prestige_panel.close_panel()
		elif _is_evolution_open():
			evolution_panel.close_panel()
		elif _is_foreman_open():
			foreman_report.close_report()
		elif _is_shop_open():
			shop_drawer.close_drawer()
		else:
			_set_paused(false)
		get_viewport().set_input_as_handled()
		return
	if _is_action_just_pressed_event(event, "pause"):
		if _is_museum_open():
			museum_panel.close_panel()
		elif _is_prestige_open():
			prestige_panel.close_panel()
		elif _is_evolution_open():
			evolution_panel.close_panel()
		elif _is_foreman_open():
			foreman_report.close_report()
		elif _is_shop_open():
			shop_drawer.close_drawer()
		else:
			_on_toggle_pause()
		get_viewport().set_input_as_handled()
		return

	if _paused or sim == null or arena == null:
		return

	# Gamepad LB/RB tab cycling across unified CommandDeckBar when any overlay panel is open
	if _is_any_panel_open() and command_deck != null and event is InputEventJoypadButton:
		var deck_jb := event as InputEventJoypadButton
		if deck_jb.pressed:
			if deck_jb.button_index == JOY_BUTTON_LEFT_SHOULDER:
				command_deck.cycle_panel(-1)
				get_viewport().set_input_as_handled()
				return
			elif deck_jb.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				command_deck.cycle_panel(1)
				get_viewport().set_input_as_handled()
				return

	# Non-pausing Live Demolition Shop toggle (Tab / E / Gamepad Y)
	if _has_shop_action and _is_action_just_pressed_event(event, "toggle_shop"):
		if sim.phase != VoxelTypes.GamePhase.TITLE:
			_toggle_shop()
			get_viewport().set_input_as_handled()
			return

	# Pointer-lock mouse look during active play when overlay panels are closed
	if event is InputEventMouseMotion and not _is_any_panel_open():
		if _is_live_play_phase(sim.phase):
			var mm := event as InputEventMouseMotion
			_aim_yaw = clampf(_aim_yaw - mm.relative.x * _look_sensitivity, -AIM_YAW_MAX_RAD, AIM_YAW_MAX_RAD)
			var y_sign: float = 1.0 if _invert_y else -1.0
			_aim_pitch = clampf(
				_aim_pitch + mm.relative.y * _look_sensitivity * y_sign,
				AIM_PITCH_MIN_RAD,
				AIM_PITCH_MAX_RAD
			)
			_push_aim_to_sim()


func _unhandled_input(event: InputEvent) -> void:
	if _paused or sim == null:
		return

	if _is_action_just_pressed_event(event, "restart"):
		if sim.phase != VoxelTypes.GamePhase.TITLE and not _is_any_panel_open():
			_on_restart_requested()
			get_viewport().set_input_as_handled()
			return

	# Live Tempo (F1-F3), Report (F4), X-Ray (F5), Replay (F6), Evolve (F7), Prestige (F8), Photo (P)
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_F1:
				_switch_tempo_live(VoxelTypes.TempoPreset.FAST)
				get_viewport().set_input_as_handled()
				return
			elif ke.keycode == KEY_F2:
				_switch_tempo_live(VoxelTypes.TempoPreset.BALANCED)
				get_viewport().set_input_as_handled()
				return
			elif ke.keycode == KEY_F3:
				_switch_tempo_live(VoxelTypes.TempoPreset.DELIBERATE)
				get_viewport().set_input_as_handled()
				return
			elif ke.keycode == KEY_F4:
				if sim.phase != VoxelTypes.GamePhase.TITLE:
					_toggle_foreman_report()
					get_viewport().set_input_as_handled()
					return
			elif ke.keycode == KEY_F5:
				if sim.phase != VoxelTypes.GamePhase.TITLE:
					_toggle_xray_mode()
					get_viewport().set_input_as_handled()
					return
			elif ke.keycode == KEY_F6:
				if sim.phase != VoxelTypes.GamePhase.TITLE:
					_toggle_collapse_replay()
					get_viewport().set_input_as_handled()
					return
			elif ke.keycode == KEY_F7:
				if sim.phase != VoxelTypes.GamePhase.TITLE:
					_toggle_evolution_panel()
					get_viewport().set_input_as_handled()
					return
			elif ke.keycode == KEY_F8:
				if sim.phase != VoxelTypes.GamePhase.TITLE:
					_toggle_prestige_panel()
					get_viewport().set_input_as_handled()
					return
			elif ke.keycode == KEY_F9:
				if sim.phase != VoxelTypes.GamePhase.TITLE:
					_toggle_museum_panel()
					get_viewport().set_input_as_handled()
					return
			elif ke.keycode == KEY_P:
				if _is_live_play_phase(sim.phase) and not _is_any_panel_open():
					_set_photo_mode(not _photo_mode)
					get_viewport().set_input_as_handled()
					return
			elif _is_live_play_phase(sim.phase) and not _is_any_panel_open() and _handle_contract_key(ke.keycode):
				get_viewport().set_input_as_handled()
				return
			elif _is_live_play_phase(sim.phase) and not _is_any_panel_open():
				if ke.keycode == KEY_Q or ke.keycode == KEY_F:
					_request_echo_clone()
					get_viewport().set_input_as_handled()
					return
				elif ke.keycode == KEY_4 or ke.keycode == KEY_5:
					_request_select_element(ke.keycode - KEY_0)
					get_viewport().set_input_as_handled()
					return
				elif ke.keycode == KEY_1 or ke.keycode == KEY_2 or ke.keycode == KEY_3:
					_request_select_element(ke.keycode - KEY_0)
					get_viewport().set_input_as_handled()
					return

	# Gamepad non-pausing Contract (D-Pad Up/Down/Left/Right) & Echo Clone (LB)
	if event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed and _is_live_play_phase(sim.phase) and not _is_any_panel_open():
			if _handle_contract_joypad(jb.button_index):
				get_viewport().set_input_as_handled()
				return
			if jb.button_index == JOY_BUTTON_LEFT_SHOULDER:
				_request_echo_clone()
				get_viewport().set_input_as_handled()
				return

	# While any non-pausing overlay panel is open, clicks go to UI while 3D arena keeps running live!
	if _is_any_panel_open():
		return

	if _is_live_play_phase(sim.phase) and _is_action_just_pressed_event(event, "deploy_echo_clone"):
		_request_echo_clone()
		get_viewport().set_input_as_handled()
		return

	# Release Hold-to-Charge Cataclysm Swing cleanly on LMB/RT release
	if _charge_held and InputMap.has_action("swing") and event.is_action_released("swing"):
		_release_charge_swing()
		get_viewport().set_input_as_handled()
		return

	# Jump & Dash are responsive immediately during live play (and skip active dramatic cinematics)
	if _is_live_play_phase(sim.phase):
		if _is_action_just_pressed_event(event, "jump"):
			_try_skip_cinematic()
			sim.request_jump()
			get_viewport().set_input_as_handled()
			return
		if _is_action_just_pressed_event(event, "dash"):
			_try_skip_cinematic()
			sim.request_dash()
			get_viewport().set_input_as_handled()
			return

	if _input_lock_timer > 0.0:
		return

	match sim.phase:
		VoxelTypes.GamePhase.SERVE:
			if _is_action_just_pressed_event(event, "serve") or _is_action_just_pressed_event(event, "swing"):
				launch_serve()
				get_viewport().set_input_as_handled()
		VoxelTypes.GamePhase.PLAYING:
			if _is_action_just_pressed_event(event, "swing"):
				_try_skip_cinematic()
				_charge_held = true
				_last_charge_tier = 0
				sim.set_charge_held(true)
				get_viewport().set_input_as_handled()
		VoxelTypes.GamePhase.STAGE_CLEAR:
			if _is_action_just_pressed_event(event, "serve"):
				_on_next_stage_requested()
				get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if _input_lock_timer > 0.0:
		_input_lock_timer = maxf(0.0, _input_lock_timer - delta)

	if _paused or _photo_mode or sim == null:
		return

	# NOTE: ShopDrawer NEVER pauses GameSim — 50-ball demolition & hired crew keep running live!
	if not sim.is_replay_playing():
		_poll_movement_look_and_bunt(delta)

	var clamped_dt: float = minf(delta, 1.0 / 30.0)
	var events: Array[Dictionary] = step_simulation(clamped_dt)
	if not events.is_empty():
		_pending_events.append_array(events)

	if sim.grid_rebuilt and arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false


func _process(delta: float) -> void:
	if sim == null:
		return

	if sim.grid_rebuilt and arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false

	if _photo_mode and arena != null:
		var pm := Vector3.ZERO
		if Input.is_key_pressed(KEY_W): pm.z -= 1.0
		if Input.is_key_pressed(KEY_S): pm.z += 1.0
		if Input.is_key_pressed(KEY_A): pm.x -= 1.0
		if Input.is_key_pressed(KEY_D): pm.x += 1.0
		if Input.is_key_pressed(KEY_E): pm.y += 1.0
		if Input.is_key_pressed(KEY_Q): pm.y -= 1.0
		arena.step_photo_camera(delta, pm, _photo_look_delta, Input.is_key_pressed(KEY_SHIFT))
		_photo_look_delta = Vector2.ZERO
		return

	if _paused:
		if _pause_synced and _pending_events.is_empty():
			return
		_pause_synced = true

	var render_dt: float = 0.0 if _paused else delta

	# Periodic 15-second Incremental autosave (desktop / Steam Deck)
	if not _paused and not _is_headless and sim.phase != VoxelTypes.GamePhase.TITLE:
		_autosave_timer += delta
		if _autosave_timer >= AUTOSAVE_INTERVAL:
			_autosave_timer = 0.0
			_save_incremental_state()

	if arena != null:
		arena.sync_from_sim(sim, _pending_events, render_dt)
		if arena.audio != null:
			var frenzy_on: bool = sim.economy != null and not sim.economy.active_frenzies.is_empty()
			var boss_on: bool = sim.boss != null and sim.boss.is_active()
			arena.audio.sync_music_state(sim.phase, sim.combo, frenzy_on, boss_on, render_dt)
	if hud != null:
		hud.update_from_sim(sim, _pending_events)
		var cam: Camera3D = get_viewport().get_camera_3d()
		hud.update_floating_popups(cam, render_dt)
	if not _pending_events.is_empty():
		_pending_events.clear()


func start_new_run() -> void:
	if sim == null:
		return
	_close_all_panels_silent()
	_cancel_charge_input()
	sim.high_score = maxi(sim.high_score, _steam_load_high_score())
	sim.start_new_run()
	_aim_yaw = 0.0
	_aim_pitch = 0.08
	_push_aim_to_sim()
	_pending_events.clear()
	_input_lock_timer = PHASE_INPUT_LOCK
	_last_phase = sim.phase
	_update_mouse_capture()
	if arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false
	if hud != null:
		hud.update_from_sim(sim, [])
	_refresh_shop_drawer()


func launch_serve() -> void:
	if sim != null:
		_push_aim_to_sim()
		sim.launch_serve()
		_update_mouse_capture()


func load_stage(index: int) -> void:
	if sim == null:
		return
	var tier: int = sim.economy.plot_tier_unlocked if sim.economy != null else 0
	sim.load_incremental_stage(index, tier, sim.material_tier, false)
	_aim_yaw = 0.0
	_aim_pitch = 0.08
	_push_aim_to_sim()
	_pending_events.clear()
	_last_phase = sim.phase
	_update_mouse_capture()
	if arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false
	if hud != null:
		hud.update_from_sim(sim, [])
	_refresh_shop_drawer()


func next_stage() -> void:
	if sim == null:
		return
	sim.next_stage()
	_aim_yaw = 0.0
	_aim_pitch = 0.08
	_push_aim_to_sim()
	_pending_events.clear()
	_input_lock_timer = PHASE_INPUT_LOCK
	_last_phase = sim.phase
	_update_mouse_capture()
	if arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false
	if hud != null:
		hud.update_from_sim(sim, [])
	_refresh_shop_drawer()


func step_simulation(dt: float) -> Array[Dictionary]:
	if sim == null:
		return []
	var events: Array[Dictionary] = sim.step(dt)
	if not events.is_empty():
		_handle_sim_events(events)
	_check_incremental_milestones()
	if sim.phase != _last_phase:
		_last_phase = sim.phase
		_update_mouse_capture()
		if sim.phase != VoxelTypes.GamePhase.PLAYING and sim.phase != VoxelTypes.GamePhase.TITLE and sim.phase != VoxelTypes.GamePhase.EXPANDING:
			_input_lock_timer = PHASE_INPUT_LOCK
	return events


func _poll_movement_look_and_bunt(delta: float) -> void:
	var is_playing: bool = (
		sim.phase == VoxelTypes.GamePhase.PLAYING
		or sim.phase == VoxelTypes.GamePhase.EXPANDING
	)
	var is_serve: bool = (sim.phase == VoxelTypes.GamePhase.SERVE)
	if (not is_playing and not is_serve) or _is_any_panel_open():
		sim.set_move_input(Vector2.ZERO)
		if sim.bunt_held:
			sim.set_bunt(false)
		if _charge_held:
			_cancel_charge_input()
		return

	# Safeguard release of Hold-to-Charge if button is no longer held
	if _charge_held and InputMap.has_action("swing") and not Input.is_action_pressed("swing"):
		_release_charge_swing()

	# 1. WASD + Left Stick movement
	var move_2d := Vector2.ZERO
	if _has_move_actions:
		move_2d = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var lstick := Vector2(
		Input.get_joy_axis(0, JOY_AXIS_LEFT_X),
		Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
	)
	if lstick.length_squared() > GAMEPAD_DEADZONE * GAMEPAD_DEADZONE:
		move_2d += lstick
	sim.set_move_input(move_2d)

	# 2. Right Stick camera look (Steam Deck / Gamepad)
	var rstick := Vector2(
		Input.get_joy_axis(0, JOY_AXIS_RIGHT_X),
		Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
	)
	var rmag_sq: float = rstick.length_squared()
	if rmag_sq > GAMEPAD_DEADZONE * GAMEPAD_DEADZONE:
		var rmag: float = sqrt(rmag_sq)
		var scaled: float = minf(1.0, (rmag - GAMEPAD_DEADZONE) / (1.0 - GAMEPAD_DEADZONE))
		var rdir: Vector2 = rstick / rmag
		var y_sign: float = 1.0 if _invert_y else -1.0
		_aim_yaw = clampf(_aim_yaw - rdir.x * scaled * _gamepad_look_speed * delta, -AIM_YAW_MAX_RAD, AIM_YAW_MAX_RAD)
		_aim_pitch = clampf(
			_aim_pitch + rdir.y * scaled * _gamepad_look_speed * 0.78 * delta * y_sign,
			AIM_PITCH_MIN_RAD,
			AIM_PITCH_MAX_RAD
		)

	_push_aim_to_sim()

	# 3. Hold-to-Bunt guard
	var bunt_pressed: bool = is_playing and _has_bunt_action and Input.is_action_pressed("bunt")
	if bunt_pressed != sim.bunt_held:
		sim.set_bunt(bunt_pressed)


func _release_charge_swing() -> void:
	_charge_held = false
	_last_charge_tier = 0
	if sim == null:
		return
	sim.set_charge_held(false)


func _cancel_charge_input() -> void:
	if not _charge_held:
		return
	_charge_held = false
	_last_charge_tier = 0
	if sim != null:
		sim.set_charge_held(false)


func _push_aim_to_sim() -> void:
	if sim == null:
		return
	var cos_p: float = cos(_aim_pitch)
	var fallback_dir := Vector3(
		-sin(_aim_yaw) * cos_p,
		sin(_aim_pitch),
		-cos(_aim_yaw) * cos_p
	).normalized()
	var fallback_pt: Vector3 = sim.player.state.pos + Vector3(0.0, 1.55, 0.0) + fallback_dir * 26.0
	sim.set_aim(_aim_yaw, _aim_pitch, fallback_pt)
	if arena != null:
		var world_pt: Vector3 = arena.compute_crosshair_world_point(sim)
		sim.set_aim(_aim_yaw, _aim_pitch, world_pt)


func _update_mouse_capture() -> void:
	if _is_headless or sim == null:
		return
	var should_capture: bool = (
		not _paused
		and not _is_any_panel_open()
		and (_photo_mode or _is_live_play_phase(sim.phase))
	)
	if should_capture != _mouse_captured:
		_mouse_captured = should_capture
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if should_capture else Input.MOUSE_MODE_VISIBLE)


func _apply_look_settings(cfg: Dictionary) -> void:
	_look_sensitivity = clampf(float(cfg.get("look_sensitivity", 0.0028)), 0.001, 0.008)
	_gamepad_look_speed = clampf(float(cfg.get("gamepad_look_speed", 2.6)), 0.8, 6.0)
	_invert_y = bool(cfg.get("invert_y", false))


func _toggle_shop() -> void:
	if shop_drawer == null:
		return
	if shop_drawer.is_open():
		shop_drawer.close_drawer()
	else:
		_cancel_charge_input()
		_close_all_panels_silent()
		_refresh_shop_drawer()
		shop_drawer.open_drawer()
		_update_mouse_capture()
		_sync_command_deck()
		if hud != null:
			hud.set_shop_open_state(true)
		if arena != null:
			arena.set_shop_open(not bool(_settings_mgr.get_value("reduce_menu_motion", false)) if _settings_mgr != null else true)


func _on_shop_closed() -> void:
	_update_mouse_capture()
	_sync_command_deck()
	if hud != null:
		hud.set_shop_open_state(false)
		hud.set_focus_blocked(_paused or _is_modal_panel_open())
	if arena != null:
		arena.set_shop_open(false)


func _close_shop_silent() -> void:
	if shop_drawer != null and shop_drawer.is_open():
		shop_drawer.close_drawer()


func _is_shop_open() -> bool:
	return shop_drawer != null and shop_drawer.is_open()


func _is_foreman_open() -> bool:
	return foreman_report != null and foreman_report.is_open()


func _close_foreman_silent() -> void:
	if foreman_report != null and foreman_report.is_open():
		foreman_report.close_report()


func _on_foreman_closed() -> void:
	_update_mouse_capture()
	_sync_command_deck()
	if hud != null:
		hud.set_focus_blocked(_paused or _is_modal_panel_open())


func _is_evolution_open() -> bool:
	return evolution_panel != null and evolution_panel.is_open()


func _close_evolution_silent() -> void:
	if evolution_panel != null and evolution_panel.is_open():
		evolution_panel.close_panel()


func _on_evolution_closed() -> void:
	_update_mouse_capture()
	_sync_command_deck()
	if hud != null:
		hud.set_focus_blocked(_paused or _is_modal_panel_open())


func _is_prestige_open() -> bool:
	return prestige_panel != null and prestige_panel.is_open()


func _close_prestige_silent() -> void:
	if prestige_panel != null and prestige_panel.is_open():
		prestige_panel.close_panel()


func _on_prestige_closed() -> void:
	_update_mouse_capture()
	_sync_command_deck()
	if hud != null:
		hud.set_focus_blocked(_paused or _is_modal_panel_open())


func _is_museum_open() -> bool:
	return museum_panel != null and museum_panel.is_open()


func _close_museum_silent() -> void:
	if museum_panel != null and museum_panel.is_open():
		museum_panel.close_panel()


func _on_museum_closed() -> void:
	_update_mouse_capture()
	_sync_command_deck()
	if hud != null:
		hud.set_focus_blocked(_paused or _is_modal_panel_open())


func _is_modal_panel_open() -> bool:
	return _is_foreman_open() or _is_evolution_open() or _is_prestige_open() or _is_museum_open()


func _is_any_panel_open() -> bool:
	return _is_shop_open() or _is_modal_panel_open()


func _get_active_panel_id() -> String:
	if _is_shop_open():
		return "shop"
	if _is_foreman_open():
		return "foreman"
	if _is_evolution_open():
		return "evolve"
	if _is_prestige_open():
		return "prestige"
	if _is_museum_open():
		return "museum"
	return ""


func _sync_command_deck() -> void:
	if command_deck == null:
		return
	var active_id: String = "" if _paused else _get_active_panel_id()
	var econ := sim.economy if sim != null else null
	command_deck.sync_state(active_id, econ)


func _open_panel_by_id(panel_id: String) -> void:
	if _paused or sim == null or sim.phase == VoxelTypes.GamePhase.TITLE:
		return
	if panel_id == _get_active_panel_id():
		return
	match panel_id:
		"shop":
			_toggle_shop()
		"foreman":
			_toggle_foreman_report()
		"evolve":
			_toggle_evolution_panel()
		"prestige":
			_toggle_prestige_panel()
		"museum":
			_toggle_museum_panel()


func _close_all_panels_silent() -> void:
	_close_shop_silent()
	_close_foreman_silent()
	_close_evolution_silent()
	_close_prestige_silent()
	_close_museum_silent()
	_sync_command_deck()


func _refresh_shop_drawer() -> void:
	if shop_drawer == null or sim == null or not ("economy" in sim):
		return
	var econ: Variant = sim.get("economy")
	if econ != null:
		shop_drawer.refresh(econ)


func _on_upgrade_bought(id: String, mode: int) -> void:
	if sim == null:
		return
	var entry: Dictionary = EconomyCatalogScript.get_entry(id)
	var is_ref: bool = bool(entry.get("is_refinery", false))
	var res: Dictionary = sim.try_buy_refinery(id) if is_ref else sim.try_buy_upgrade(id, mode)

	if not bool(res.get("ok", false)):
		return

	if is_ref and int(res.get("total_transmutes", 0)) >= 5:
		_steam_unlock("ACH_REFINERY_MASTER")
	_steam_rumble(0.22, 0.35, 0.07, 2)

	if sim.grid_rebuilt and arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false

	_check_incremental_milestones()
	_refresh_shop_drawer()
	_save_incremental_state()


func _on_ascend_requested() -> void:
	if sim == null:
		return
	var res: Dictionary = sim.request_ascension()
	if not bool(res.get("ok", false)):
		return

	_steam_unlock("ACH_FIRST_ASCENSION")
	_steam_blast_rumble(1.0)
	if sim.grid_rebuilt and arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false
	_refresh_shop_drawer()
	_save_incremental_state()


func _on_farm_tier_toggled(_farm: bool) -> void:
	_save_incremental_state()


func _check_incremental_milestones() -> void:
	if sim == null or sim.economy == null:
		return
	var econ := sim.economy
	if econ.get_total_crew_count() >= 1:
		_steam_unlock("ACH_FIRST_HIRE")
	if sim.active_ball_count >= 10 or econ.cached_max_balls >= 10:
		_steam_unlock("ACH_TEN_BALLS")
	var life_scrap: float = econ.lifetime_scrap
	if life_scrap >= 1000000.0:
		_steam_unlock("ACH_MILLION_SCRAP")
	if life_scrap >= 1000000000.0:
		_steam_unlock("ACH_BILLION_SCRAP")


func _handle_bat_hit_event(ev: Dictionary) -> void:
	var grade: int = int(ev.get("grade", 0))
	if bool(ev.get("meteor", false)):
		_steam_rumble(0.70, 1.0, 0.24, 4)
		_steam_unlock("ACH_METEOR_STRIKE")
		_steam_unlock("ACH_FIRST_SWEET_SPOT")
	elif grade == VoxelTypes.HitGrade.SWEET_SPOT:
		_steam_rumble(0.45, 0.85, 0.16, 3)
		_steam_unlock("ACH_FIRST_SWEET_SPOT")
	elif grade == VoxelTypes.HitGrade.GOOD:
		_steam_rumble(0.25, 0.45, 0.09, 2)
	elif grade == VoxelTypes.HitGrade.BUNT:
		_steam_rumble(0.18, 0.12, 0.06, 1)
	else:
		_steam_rumble(0.20, 0.25, 0.07, 1)


func _handle_sim_events(events: Array[Dictionary]) -> void:
	for ev: Dictionary in events:
		var ev_type: String = str(ev.get("type", ""))
		match ev_type:
			"bat_hit":
				_handle_bat_hit_event(ev)

			"brick_break":
				var combo: int = int(ev.get("combo", 0))
				if combo >= 25:
					_steam_unlock("ACH_COMBO_25")
				var kind: int = int(ev.get("kind", 0))
				if kind == VoxelTypes.BrickKind.CORE:
					_steam_rumble(0.45, 0.72, 0.16, 3)

			"reaction":
				_steam_unlock("ACH_FIRST_REACTION")
				_steam_blast_rumble(0.85)

			"collapse":
				var col_cnt: int = int(ev.get("count", ev.get("voxel_count", 0)))
				if col_cnt >= 12:
					_steam_unlock("ACH_TOWER_COLLAPSE")
					_steam_blast_rumble(0.95)

			"golden_pinata_smashed":
				_steam_unlock("ACH_GOLDEN_METEOR")
				_steam_blast_rumble(0.95)

			"orbital_strike":
				_steam_unlock("ACH_ORBITAL_STRIKE")
				_steam_blast_rumble(1.0)

			"stage_expand":
				_steam_blast_rumble(0.80)
				_save_incremental_state()

			"ascension":
				_steam_unlock("ACH_FIRST_ASCENSION")
				_save_incremental_state()

			"currency_unlocked":
				_handle_currency_unlocked_event(ev)

			"refinery_transmute":
				if arena != null and arena.audio != null:
					arena.audio.play_refinery_transmute()
				if sim != null and sim.economy != null:
					if sim.economy.total_refinery_transmutes >= 5:
						_steam_unlock("ACH_REFINERY_MASTER")
				_save_incremental_state()

			"turret_frozen":
				_steam_unlock("ACH_FROST_TURRET")
				_steam_rumble(0.32, 0.55, 0.14, 2)

			"prism_split":
				_steam_unlock("ACH_MULTIBALL")
				_steam_rumble(0.38, 0.50, 0.12, 2)

			"hazard_parried":
				_steam_unlock("ACH_PARRY_FIREBALL")
				_steam_rumble(0.62, 0.90, 0.18, 4)

			"daily_challenge_complete":
				var d_lb: String = str(ev.get("leaderboard_name", ""))
				var d_score: int = int(ev.get("score", 0))
				var d_ms: int = int(round(float(ev.get("clear_sec", 0.0)) * 1000.0))
				var s_node := _get_steam_bridge()
				if s_node != null:
					s_node.submit_daily_leaderboard_score(d_lb, d_score, d_ms)
				_steam_rumble(0.65, 0.95, 0.25, 4)

			"combo_break":
				if arena != null and arena.audio != null:
					arena.audio.play_combo_break()

			"echo_clone_deployed":
				if arena != null and arena.audio != null:
					arena.audio.play_echo_clone_deploy()
				_steam_rumble(0.24, 0.42, 0.08, 2)

			"contract_offered":
				if arena != null and arena.audio != null:
					arena.audio.play_contract_offer()

			"contract_accepted":
				if arena != null and arena.audio != null:
					arena.audio.play_contract_accept()

			"contract_progress", "contract_completed":
				if arena != null and arena.audio != null:
					arena.audio.play_contract_progress()
				_steam_rumble(0.32, 0.56, 0.12, 2)

			"contract_settled":
				if arena != null and arena.audio != null:
					arena.audio.play_contract_complete()
				_steam_rumble(0.48, 0.78, 0.18, 3)
				_save_incremental_state()

			"explosion":
				_steam_blast_rumble(0.90)

			"final_core_shatter":
				_steam_blast_rumble(0.92)

			"boss_phase_shift":
				_steam_blast_rumble(0.85)

			"boss_defeated":
				_steam_blast_rumble(1.0)
				_save_incremental_state()

			"earthquake_tremor":
				_steam_blast_rumble(0.65)

			"equipment_dropped":
				_steam_blast_rumble(0.90)
				_save_incremental_state()

			"tier_evolved":
				_steam_rumble(0.45, 0.72, 0.16, 3)

			"stage_clear":
				var cleared_idx: int = int(ev.get("stage_index", sim.stage_index))
				if cleared_idx == 0:
					_steam_unlock("ACH_STAGE_CLEAR_1")
				_sync_high_score(sim.score, false)
				_save_incremental_state()

			"game_over":
				_sync_high_score(sim.score, true)
				_save_incremental_state()

			"victory":
				_steam_unlock("ACH_CAMPAIGN_CLEAR")
				_sync_high_score(sim.score, true)
				_save_incremental_state()


func _on_play_requested() -> void:
	_set_paused(false)
	if _has_loaded_save and sim != null:
		_has_loaded_save = false
		sim.sync_after_load()
		_aim_yaw = 0.0
		_aim_pitch = 0.08
		_push_aim_to_sim()
		_pending_events.clear()
		_input_lock_timer = PHASE_INPUT_LOCK
		_last_phase = sim.phase
		_update_mouse_capture()
		if arena != null:
			arena.setup_from_sim(sim)
			sim.grid_rebuilt = false
		if hud != null:
			hud.update_from_sim(sim, [])
			if _pending_offline_scrap > 0.0:
				hud.show_offline_banner(_pending_offline_sec, _pending_offline_scrap, _pending_offline_breakdown)
				_pending_offline_scrap = 0.0
				_pending_offline_sec = 0.0
				_pending_offline_breakdown.clear()
		_refresh_shop_drawer()
		_save_incremental_state()
	else:
		start_new_run()


func _on_next_stage_requested() -> void:
	_set_paused(false)
	next_stage()


func _on_restart_requested() -> void:
	_set_paused(false)
	start_new_run()


func _open_guide(page: int) -> void:
	_set_paused(true)
	settings_menu.select_page(page)


func _on_toggle_pause() -> void:
	_set_paused(not _paused)


func _on_resume_requested() -> void:
	_set_paused(false)


func _on_quit_requested() -> void:
	_save_incremental_state()
	if sim != null and sim.score > 0:
		_sync_high_score(sim.score, true)
	get_tree().quit()


func _set_paused(paused: bool) -> void:
	if paused:
		_close_all_panels_silent()
	_paused = paused
	_pause_synced = false
	if _paused:
		_cancel_charge_input()
	_update_mouse_capture()
	_sync_command_deck()
	if hud != null:
		hud.set_focus_blocked(_paused or _is_modal_panel_open())
	if settings_menu != null:
		if _paused:
			if sim != null and "economy" in sim and sim.get("economy") != null:
				settings_menu.set_hide_contract_offers(bool(sim.get("economy").get("hide_contract_offers")))
			settings_menu.open_menu(sim)
		else:
			settings_menu.close_menu()


func _on_hide_contract_offers_toggled(hidden: bool) -> void:
	if sim == null or sim.economy == null:
		return
	sim.economy.hide_contract_offers = hidden
	if sim.contracts != null:
		sim.contracts.configure_flags(sim.economy.contracts_enabled, hidden)
	_save_incremental_state()


func _on_contract_accept(contract_id: String) -> void:
	if sim == null:
		return
	if sim.accept_contract(contract_id):
		_steam_rumble(0.24, 0.42, 0.08, 2)


func _on_contract_skip() -> void:
	if sim == null:
		return
	sim.skip_contract()


func _handle_contract_key(keycode: Key) -> bool:
	if hud == null:
		return false
	var card := hud.get_contract_card()
	if card == null or not card.has_active_offer():
		return false
	if keycode == KEY_C:
		_on_contract_accept(card.get_selected_offer_id())
		return true
	if keycode == KEY_V:
		_on_contract_skip()
		return true
	if keycode == KEY_X:
		card.cycle_offer_selection(1)
		return true
	return false


func _handle_contract_joypad(btn_idx: int) -> bool:
	if hud == null:
		return false
	var card := hud.get_contract_card()
	if card == null or not card.has_active_offer():
		return false
	if btn_idx == JOY_BUTTON_DPAD_UP:
		_on_contract_accept(card.get_selected_offer_id())
		return true
	if btn_idx == JOY_BUTTON_DPAD_DOWN:
		_on_contract_skip()
		return true
	if btn_idx == JOY_BUTTON_DPAD_LEFT:
		card.cycle_offer_selection(-1)
		return true
	if btn_idx == JOY_BUTTON_DPAD_RIGHT:
		card.cycle_offer_selection(1)
		return true
	return false


func _request_echo_clone() -> void:
	if sim != null:
		sim.request_echo_clone()


func _request_select_element(elem_id: int) -> void:
	if sim != null:
		sim.request_select_element(elem_id)


func _toggle_foreman_report() -> void:
	if foreman_report == null or sim == null:
		return
	if foreman_report.is_open():
		foreman_report.close_report()
	else:
		_cancel_charge_input()
		_close_all_panels_silent()
		foreman_report.open_report(sim.economy, sim.last_away_report)
		_update_mouse_capture()
		_sync_command_deck()
		if hud != null:
			hud.set_focus_blocked(true)


func _toggle_evolution_panel() -> void:
	if evolution_panel == null or sim == null:
		return
	if evolution_panel.is_open():
		evolution_panel.close_panel()
	else:
		_cancel_charge_input()
		_close_all_panels_silent()
		evolution_panel.open_panel(sim.economy)
		_update_mouse_capture()
		_sync_command_deck()
		if hud != null:
			hud.set_focus_blocked(true)


func _on_evolution_unlock_requested(evo_id: String) -> void:
	if sim == null or not sim.try_unlock_evolution(evo_id):
		return
	_steam_rumble(0.45, 0.78, 0.18, 3)
	var spec: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	if hud != null and not spec.is_empty():
		hud.trigger_callout("EVOLVED: %s!" % str(spec.get("name", evo_id)).to_upper(), Color(1.0, 0.82, 0.24), 5, 1.8)
	if evolution_panel != null:
		evolution_panel.refresh(sim.economy)
	_refresh_shop_drawer()
	_sync_command_deck()
	_save_incremental_state()


func _on_evolution_select_requested(evo_id: String) -> void:
	if sim == null or not sim.select_evolution(evo_id):
		return
	if evolution_panel != null:
		evolution_panel.refresh(sim.economy)
	_save_incremental_state()


func _toggle_prestige_panel() -> void:
	if prestige_panel == null or sim == null:
		return
	if prestige_panel.is_open():
		prestige_panel.close_panel()
	else:
		_cancel_charge_input()
		_close_all_panels_silent()
		prestige_panel.open_panel(sim.economy)
		_update_mouse_capture()
		_sync_command_deck()
		if hud != null:
			hud.set_focus_blocked(true)


func _on_prestige_node_buy_requested(node_id: String) -> void:
	if sim == null or not sim.try_buy_prestige_node(node_id):
		return
	if arena != null and arena.audio != null:
		arena.audio.play_evolution_unlock()
	_steam_rumble(0.32, 0.58, 0.12, 2)
	if prestige_panel != null:
		prestige_panel.refresh(sim.economy)
	_refresh_shop_drawer()
	_save_incremental_state()


func _on_prestige_respec_requested() -> void:
	if sim == null:
		return
	var refunded: int = sim.respec_prestige_tree()
	if refunded <= 0:
		return
	if hud != null:
		hud.trigger_callout("RESPEC COMPLETE: +%d PERMITS REFUNDED!" % refunded, Color(1.0, 0.82, 0.24), 5, 1.8)
	if prestige_panel != null:
		prestige_panel.refresh(sim.economy)
	_refresh_shop_drawer()
	_save_incremental_state()


func _on_foreman_config_changed(cfg: Dictionary) -> void:
	if sim == null:
		return
	sim.set_foreman_config(cfg)
	if prestige_panel != null:
		prestige_panel.refresh(sim.economy)
	_save_incremental_state()


func _toggle_museum_panel() -> void:
	if museum_panel == null or sim == null:
		return
	if museum_panel.is_open():
		museum_panel.close_panel()
	else:
		_cancel_charge_input()
		_close_all_panels_silent()
		var s_node := _get_steam_bridge()
		var ws_list: Array[Dictionary] = s_node.list_workshop_stages() if s_node != null else CustomStageLoaderScript.list_local_custom_stages()
		museum_panel.open_panel(sim.economy, -1, ws_list)
		_update_mouse_capture()
		_sync_command_deck()
		if hud != null:
			hud.set_focus_blocked(true)


func _on_equip_item_requested(item_id: String) -> void:
	if sim == null or not sim.equip_item(item_id):
		return
	if museum_panel != null:
		museum_panel.refresh(sim.economy)
	_refresh_shop_drawer()
	_sync_command_deck()
	_save_incremental_state()


func _on_unequip_slot_requested(slot: String) -> void:
	if sim == null or not sim.unequip_slot(slot):
		return
	if museum_panel != null:
		museum_panel.refresh(sim.economy)
	_refresh_shop_drawer()
	_sync_command_deck()
	_save_incremental_state()


func _on_play_sample_vox_requested() -> void:
	if sim == null:
		return
	var bytes: PackedByteArray = CustomStageLoaderScript.create_sample_custom_vox_bytes()
	var res: Dictionary = sim.load_custom_vox_stage_bytes(bytes, "Workshop Sample Fortress")
	_apply_custom_vox_load_result(res)


func _on_play_custom_vox_path_requested(path: String) -> void:
	if sim == null:
		return
	var res: Dictionary = sim.load_custom_vox_stage_path(path)
	_apply_custom_vox_load_result(res)


func _apply_custom_vox_load_result(res: Dictionary) -> void:
	if not bool(res.get("ok", false)):
		if museum_panel != null:
			museum_panel.set_workshop_status(false, "Load failed: %s" % str(res.get("error", "invalid .vox")))
		return
	_close_all_panels_silent()
	_aim_yaw = 0.0
	_aim_pitch = 0.08
	_push_aim_to_sim()
	_pending_events.clear()
	_last_phase = sim.phase
	_update_mouse_capture()
	if arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false
	if hud != null:
		hud.update_from_sim(sim, [])
		hud.trigger_callout("CUSTOM .VOX STAGE LOADED!", Color(1.0, 0.82, 0.24), 6, 2.0)
	_refresh_shop_drawer()


func _start_daily_challenge() -> void:
	if sim == null:
		return
	_set_paused(false)
	_close_all_panels_silent()
	var info: Dictionary = sim.start_daily_challenge()
	_aim_yaw = 0.0
	_aim_pitch = 0.08
	_push_aim_to_sim()
	_pending_events.clear()
	_last_phase = sim.phase
	_update_mouse_capture()
	if arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false
	if hud != null:
		hud.set_daily_status(true, str(info.get("date_utc", "")))
		hud.update_from_sim(sim, [])
	_refresh_shop_drawer()


func _exit_daily_challenge() -> void:
	if sim == null or not sim.is_daily_challenge_active():
		return
	sim.exit_daily_challenge()
	_aim_yaw = 0.0
	_aim_pitch = 0.08
	_push_aim_to_sim()
	_pending_events.clear()
	_last_phase = sim.phase
	_update_mouse_capture()
	if arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false
	if hud != null:
		hud.set_daily_status(false)
		hud.update_from_sim(sim, [])
	_refresh_shop_drawer()


func _toggle_xray_mode() -> void:
	if arena == null:
		return
	var next_on: bool = not arena.is_xray_mode()
	arena.set_xray_mode(next_on)
	if hud != null:
		hud.trigger_callout("STRUCTURAL X-RAY ON [F5]" if next_on else "STRUCTURAL X-RAY OFF", Color(0.22, 0.92, 1.0), 4, 1.1)


func _toggle_collapse_replay() -> void:
	if sim == null:
		return
	if sim.is_replay_playing():
		sim.stop_replay_playback()
		sim.start_replay_recording()
		if hud != null:
			hud.trigger_callout("REPLAY STOPPED", Color(0.7, 0.85, 1.0), 4, 1.0)
		return
	if sim.has_valid_replay_recording():
		var rec: Dictionary = sim.stop_replay_recording()
		if int(rec.get("total_ticks", 0)) > 0:
			_last_recording = rec
	if _last_recording.is_empty() or int(_last_recording.get("total_ticks", 0)) <= 0:
		sim.start_replay_recording()
		if hud != null:
			hud.trigger_callout("RECORDING REPLAY [F6]", Color(1.0, 0.82, 0.24), 4, 1.1)
		return
	if sim.start_replay_playback(_last_recording):
		if arena != null:
			arena.setup_from_sim(sim)
			sim.grid_rebuilt = false
		if hud != null:
			hud.trigger_callout("PLAYING REPLAY [F6 STOP]", Color(1.0, 0.82, 0.24), 4, 1.4)
	else:
		sim.start_replay_recording()


func _set_photo_mode(enabled: bool) -> void:
	if arena == null or sim == null:
		return
	if _photo_mode == enabled:
		return
	_photo_mode = enabled
	_photo_look_delta = Vector2.ZERO
	if _photo_mode:
		_cancel_charge_input()
		_close_all_panels_silent()
	arena.set_photo_mode(_photo_mode)
	if hud != null:
		hud.set_photo_mode(_photo_mode)
	_update_mouse_capture()


func _save_photo_screenshot() -> void:
	if _is_headless:
		return
	var dir_path := "user://screenshots"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var out_path := "%s/voxel_slugger_%d.png" % [dir_path, int(Time.get_unix_time_from_system())]
	var tex: ViewportTexture = get_viewport().get_texture()
	if tex != null:
		var img: Image = tex.get_image()
		if img != null and img.save_png(out_path) == OK and hud != null:
			hud.set_photo_mode(true, "SAVED %s  ·  P/Esc Exit" % out_path)


func _try_skip_cinematic() -> void:
	if arena != null:
		arena.skip_active_cinematic()


func _apply_loaded_m4_settings(cfg_v: Variant) -> void:
	if sim == null or sim.economy == null or not (cfg_v is Dictionary):
		return
	var cfg: Dictionary = cfg_v as Dictionary
	if cfg.is_empty():
		return
	if cfg.has("damage_number_density"):
		sim.economy.damage_number_density = clampi(int(cfg["damage_number_density"]), 0, 2)
	if cfg.has("camera_shake_scale"):
		sim.economy.camera_shake_scale = clampf(float(cfg["camera_shake_scale"]), 0.0, 1.0)
	if cfg.has("colorblind_mode"):
		sim.economy.colorblind_mode = bool(cfg["colorblind_mode"])
	if cfg.has("cinematics_enabled"):
		sim.economy.cinematics_enabled = bool(cfg["cinematics_enabled"])


func _apply_m4_economy_settings() -> void:
	if sim == null or sim.economy == null:
		return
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


func _on_damage_density_changed(density: int) -> void:
	if sim == null or sim.economy == null:
		return
	sim.economy.damage_number_density = clampi(density, 0, 2)
	if hud != null:
		hud.set_popup_density(sim.economy.damage_number_density)
	_save_incremental_state()


func _on_camera_shake_changed(scale: float) -> void:
	if sim == null or sim.economy == null:
		return
	sim.economy.camera_shake_scale = clampf(scale, 0.0, 1.0)
	if arena != null:
		arena.set_camera_shake_scale(sim.economy.camera_shake_scale)
	_save_incremental_state()


func _on_colorblind_toggled(enabled: bool) -> void:
	if sim == null or sim.economy == null:
		return
	sim.economy.colorblind_mode = enabled
	if hud != null:
		hud.set_colorblind_mode(enabled)
	if arena != null:
		arena.set_colorblind_mode(enabled)
	_save_incremental_state()


func _on_cinematics_toggled(enabled: bool) -> void:
	if sim == null or sim.economy == null:
		return
	sim.economy.cinematics_enabled = enabled
	if arena != null:
		arena.set_cinematics_enabled(enabled)
	_save_incremental_state()


func _on_cosmetic_trail_selected(trail_id: String) -> void:
	if sim == null or sim.economy == null:
		return
	if sim.economy.set_cosmetic_trail(trail_id):
		if arena != null:
			arena.set_cosmetic_trail(trail_id)
		if settings_menu != null:
			settings_menu.sync_m4_economy(sim.economy)
		_save_incremental_state()


func _on_save_export_requested() -> void:
	if sim == null or settings_menu == null:
		return
	var encoded: String = SaveManagerScript.export_from_sim(sim)
	if encoded.is_empty():
		settings_menu.set_import_status(false, "Export failed: unable to encode save state.")
		return
	if not _is_headless:
		DisplayServer.clipboard_set(encoded)
	settings_menu.set_export_result(encoded)


func _on_save_import_confirmed(encoded: String) -> void:
	if sim == null or settings_menu == null:
		return
	var res: Dictionary = SaveManagerScript.import_save_string(encoded, _get_steam_bridge())
	if not bool(res.get("ok", false)):
		settings_menu.set_import_status(false, "Import rejected (%s). Existing save preserved." % str(res.get("reason", "error")))
		return
	var lres: Dictionary = SaveManagerScript.load_game(sim, _get_steam_bridge())
	_apply_loaded_m4_settings(lres.get("settings", {}))
	sim.sync_after_load()
	_apply_m4_economy_settings()
	if arena != null:
		arena.setup_from_sim(sim)
		sim.grid_rebuilt = false
	if hud != null:
		hud.update_from_sim(sim, [])
	_refresh_shop_drawer()
	settings_menu.sync_m4_economy(sim.economy)
	settings_menu.set_import_status(true, "Import complete! Previous save backed up to .bak1.")


func _on_settings_changed(cfg: Dictionary) -> void:
	_apply_look_settings(cfg)
	if sim != null:
		var cfg_tempo: int = int(cfg.get("gameplay_tempo", sim.tempo_preset))
		if cfg_tempo != sim.tempo_preset:
			sim.set_tempo_preset(cfg_tempo)
	if arena != null:
		arena.apply_graphics_settings(cfg)
		if arena.audio != null:
			arena.audio.set_music_volume_linear(float(cfg.get("music_vol", 0.65)))


func _switch_tempo_live(preset: int) -> void:
	if sim == null:
		return
	sim.set_tempo_preset(preset)
	var settings_node := _get_settings_manager()
	if settings_node != null:
		settings_node.set_setting("gameplay_tempo", sim.tempo_preset, true)
	if hud != null and sim.tempo != null:
		hud.show_tempo_toast(sim.tempo.code, sim.tempo.label, sim.tempo_preset)


func _on_achievement_unlocked(achievement_id: String) -> void:
	if hud != null:
		hud.show_achievement_toast(achievement_id)


func _handle_currency_unlocked_event(ev: Dictionary) -> void:
	var cur_id: String = str(ev.get("currency", ""))
	if arena != null and arena.audio != null:
		arena.audio.play_currency_unlock(cur_id)
	_steam_rumble(0.45, 0.72, 0.18, 3)
	if cur_id == "essence":
		_steam_unlock("ACH_UNLOCK_ESSENCE")
	elif cur_id == "relics":
		_steam_unlock("ACH_UNLOCK_RELICS")
	_save_incremental_state()


func _save_incremental_state() -> void:
	if _is_headless or sim == null:
		return
	SaveManagerScript.save_game(sim, _get_steam_bridge())


func _is_live_play_phase(phase: int) -> bool:
	return (
		phase == VoxelTypes.GamePhase.SERVE
		or phase == VoxelTypes.GamePhase.PLAYING
		or phase == VoxelTypes.GamePhase.EXPANDING
	)


func _is_action_just_pressed_event(event: InputEvent, action_name: String) -> bool:
	if not InputMap.has_action(action_name):
		return false
	if event is InputEventJoypadMotion:
		return event.is_action_pressed(action_name, false) and Input.is_action_just_pressed(action_name)
	return event.is_action_pressed(action_name, false)


func _get_settings_manager() -> SettingsManagerScript:
	if not is_instance_valid(_settings_mgr):
		_settings_mgr = get_node_or_null("/root/SettingsManager") as SettingsManagerScript
	return _settings_mgr


func _get_steam_bridge() -> SteamBridgeScript:
	if not is_instance_valid(_steam_bridge):
		_steam_bridge = get_node_or_null("/root/SteamBridge") as SteamBridgeScript
	return _steam_bridge


func _steam_load_high_score() -> int:
	var steam_node := _get_steam_bridge()
	return steam_node.load_high_score() if steam_node != null else 0


func _sync_high_score(score: int, submit_leaderboard: bool) -> void:
	if sim != null:
		sim.high_score = maxi(sim.high_score, score)
	var steam_node := _get_steam_bridge()
	if steam_node == null:
		return
	steam_node.save_high_score(score)
	if submit_leaderboard:
		steam_node.submit_score(score)


func _steam_unlock(ach_id: String) -> void:
	var steam_node := _get_steam_bridge()
	if steam_node != null:
		steam_node.unlock_achievement(ach_id)


func _steam_rumble(weak: float, strong: float, duration: float, priority: int = 1) -> void:
	var steam_node := _get_steam_bridge()
	if steam_node != null:
		steam_node.trigger_rumble(weak, strong, duration, priority)


func _steam_blast_rumble(intensity: float) -> void:
	var steam_node := _get_steam_bridge()
	if steam_node != null:
		steam_node.trigger_blast_rumble(intensity)
