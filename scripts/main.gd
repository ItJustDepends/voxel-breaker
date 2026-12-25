class_name MainController
extends Node

## Top-level orchestrator connecting GameSim (120 Hz), ArenaController, HudController,
## PanelDeckCoordinator, and session controllers (GameModeController, PersistenceCoordinator,
## ReplaySessionController). Strictly <= 33 KB; zero dynamic dispatch.

const GameModeControllerScript := preload("res://scripts/session/game_mode_controller.gd")
const PersistenceCoordinatorScript := preload("res://scripts/session/persistence_coordinator.gd")
const ReplaySessionControllerScript := preload("res://scripts/session/replay_session_controller.gd")
const PanelDeckCoordinatorScript := preload("res://scripts/session/panel_deck_coordinator.gd")
const ShopDrawerScript := preload("res://scripts/ui/shop_drawer.gd")
const ForemanReportScript := preload("res://scripts/ui/foreman_report.gd")
const EvolutionPanelScript := preload("res://scripts/ui/evolution_panel.gd")
const PrestigeTreePanelScript := preload("res://scripts/ui/prestige_tree_panel.gd")
const MuseumPanelScript := preload("res://scripts/ui/museum_panel.gd")
const TrialsPanelScript := preload("res://scripts/ui/trials_panel.gd")
const StageEditorUiScript := preload("res://scripts/ui/stage_editor_ui.gd")
const CommandDeckBarScript := preload("res://scripts/ui/command_deck_bar.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const SettingsManagerScript := preload("res://scripts/steam/settings_manager.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")

const ARENA_SCENE_PATH := "res://scenes/arena.tscn"
const HUD_SCENE_PATH := "res://scenes/ui/hud.tscn"
const GAMEPAD_DEADZONE := 0.18
const PHASE_INPUT_LOCK := 0.24
const AIM_YAW_MAX_RAD := 0.9599310886
const AIM_PITCH_MIN_RAD := -0.4886921906
const AIM_PITCH_MAX_RAD := 0.7330382858

var sim: GameSim
var arena: ArenaController
var hud: HudController
var mode_ctrl: GameModeControllerScript
var persistence: PersistenceCoordinatorScript
var replay_session: ReplaySessionControllerScript
var panel_deck: PanelDeckCoordinatorScript

var shop_drawer: ShopDrawerScript
var foreman_report: ForemanReportScript
var evolution_panel: EvolutionPanelScript
var prestige_panel: PrestigeTreePanelScript
var museum_panel: MuseumPanelScript
var trials_panel: TrialsPanelScript
var stage_editor_ui: StageEditorUiScript
var command_deck: CommandDeckBarScript
var settings_menu: SettingsMenu

var _last_recording: Dictionary:
	get: return replay_session._last_recording if replay_session != null else {}
	set(v):
		if replay_session != null: replay_session.set_last_recording(v)

var _paused: bool = false
var _pause_synced: bool = false
var _is_headless: bool = false
var _mouse_captured: bool = false
var _charge_held: bool = false
var _boot_continue_pending: bool = false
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
var _clubhouse_3d_mode: bool = false
var _clubhouse_look_delta: Vector2 = Vector2.ZERO


func _ready() -> void:
	PanelDeckCoordinatorScript.bind_menu_controls()
	_is_headless = (DisplayServer.get_name() == "headless")
	_settings_mgr = get_node_or_null("/root/SettingsManager") as SettingsManagerScript
	_steam_bridge = get_node_or_null("/root/SteamBridge") as SteamBridgeScript
	_has_bunt_action = InputMap.has_action("bunt")
	_has_shop_action = InputMap.has_action("toggle_shop")
	_has_move_actions = InputMap.has_action("move_left") and InputMap.has_action("move_right") and InputMap.has_action("move_forward") and InputMap.has_action("move_back")

	sim = GameSim.new()
	mode_ctrl = GameModeControllerScript.new()
	persistence = PersistenceCoordinatorScript.new(mode_ctrl)
	replay_session = ReplaySessionControllerScript.new(mode_ctrl)
	panel_deck = PanelDeckCoordinatorScript.new()
	sim.high_score = _steam_load_high_score()

	var boot_res: Dictionary = persistence.load_on_boot(sim, _get_steam_bridge(), _is_headless)
	_boot_continue_pending = bool(boot_res.get("loaded", false))
	panel_deck.apply_loaded_m4_settings(sim, boot_res.get("settings", {}))

	arena = _mount_scene("Arena", ARENA_SCENE_PATH) as ArenaController
	hud = _mount_scene("Hud", HUD_SCENE_PATH) as HudController
	panel_deck.mount_panels(self)
	shop_drawer = panel_deck.shop_drawer
	settings_menu = panel_deck.settings_menu
	foreman_report = panel_deck.foreman_report
	evolution_panel = panel_deck.evolution_panel
	prestige_panel = panel_deck.prestige_panel
	museum_panel = panel_deck.museum_panel
	trials_panel = panel_deck.trials_panel
	stage_editor_ui = panel_deck.stage_editor_ui
	command_deck = panel_deck.command_deck

	panel_deck.connect_all_signals(self, hud, sim, _get_settings_manager(), _get_steam_bridge())
	panel_deck.apply_m4_economy_settings(sim, hud, arena)
	if foreman_report != null and not sim.last_away_report.is_empty():
		foreman_report.set_away_report(sim.last_away_report)

	var settings_node := _get_settings_manager()
	if settings_node != null:
		var cfg: Dictionary = settings_node.get_settings()
		_apply_look_settings(cfg)
		sim.set_tempo_preset(int(cfg.get("gameplay_tempo", VoxelTypes.TempoPreset.BALANCED)))
		arena.apply_graphics_settings(cfg)
		if arena.audio != null: arena.audio.set_music_volume_linear(float(cfg.get("music_vol", 0.65)))
	arena.warm_up_shaders()

	if sim.phase == VoxelTypes.GamePhase.TITLE and sim.grid != null and sim.grid.solid_count == 0:
		if _boot_continue_pending: sim.sync_after_load()
		else: sim.load_incremental_stage(0, 0, 1, false)
		sim.phase = VoxelTypes.GamePhase.TITLE
		sim.grid_rebuilt = false
	_reset_view_from_sim(false)


func _mount_scene(node_name: String, scene_path: String) -> Node:
	var existing: Node = get_node_or_null(node_name)
	if existing != null: return existing
	var ps := load(scene_path) as PackedScene
	if ps == null: return null
	var inst: Node = ps.instantiate()
	inst.name = node_name
	add_child(inst)
	return inst


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and persistence != null:
		persistence.on_app_close(sim, _get_steam_bridge(), _is_headless)
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		var out: bool = (what == NOTIFICATION_APPLICATION_FOCUS_OUT)
		SettingsManagerScript.set_background_throttled(out)
		if arena != null: arena.set_background_throttled(out)


func _exit_tree() -> void:
	if not _is_headless and _mouse_captured:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_mouse_captured = false


func _input(event: InputEvent) -> void:
	if panel_deck != null:
		panel_deck.update_input_device(event, hud, _get_steam_bridge())
		if panel_deck.stage_editor_open:
			if panel_deck.handle_stage_editor_input(event, get_viewport(), arena, hud): get_viewport().set_input_as_handled()
			return
	if _clubhouse_3d_mode:
		_handle_clubhouse_3d_input(event)
		return
	if _photo_mode:
		_handle_photo_input(event)
		return
	if (_paused or panel_deck.is_any_panel_open()) and event.is_action_pressed("ui_cancel"):
		if not panel_deck.close_topmost_panel(): _set_paused(false)
		get_viewport().set_input_as_handled()
		return
	if _is_action_just_pressed_event(event, "pause"):
		if not panel_deck.close_topmost_panel(): _on_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if _paused or sim == null or arena == null: return
	if panel_deck.handle_deck_gamepad_input(event, _paused):
		get_viewport().set_input_as_handled()
		return
	if _has_shop_action and _is_action_just_pressed_event(event, "toggle_shop") and sim.phase != VoxelTypes.GamePhase.TITLE:
		_toggle_shop()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and not panel_deck.is_any_panel_open() and _is_live_play_phase(sim.phase):
		var mm := event as InputEventMouseMotion
		_aim_yaw = clampf(_aim_yaw - mm.relative.x * _look_sensitivity, -AIM_YAW_MAX_RAD, AIM_YAW_MAX_RAD)
		_aim_pitch = clampf(_aim_pitch + mm.relative.y * _look_sensitivity * (1.0 if _invert_y else -1.0), AIM_PITCH_MIN_RAD, AIM_PITCH_MAX_RAD)
		_push_aim_to_sim()


func _handle_photo_input(event: InputEvent) -> void:
	var r: Dictionary = PanelDeckCoordinatorScript.handle_photo_input(event, _photo_look_delta)
	_photo_look_delta = r["look"]
	if r["action"] == "exit": _set_photo_mode(false); get_viewport().set_input_as_handled()
	elif r["action"] == "shot": _save_photo_screenshot(); get_viewport().set_input_as_handled()


func _handle_clubhouse_3d_input(event: InputEvent) -> void:
	var r: Dictionary = PanelDeckCoordinatorScript.handle_clubhouse_3d_input(event, _clubhouse_look_delta)
	_clubhouse_look_delta = r["look"]
	if r["action"] == "exit": _set_clubhouse_3d_mode(false); get_viewport().set_input_as_handled()
	elif r["action"] == "swing": PanelDeckCoordinatorScript.swing_clubhouse_dummy(sim, arena, hud, _get_steam_bridge()); get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _paused or sim == null: return
	if panel_deck.try_skip_intro_input(event, arena, hud): get_viewport().set_input_as_handled(); return
	if _is_action_just_pressed_event(event, "restart") and sim.phase != VoxelTypes.GamePhase.TITLE and not panel_deck.is_any_panel_open():
		_on_restart_requested(); get_viewport().set_input_as_handled(); return
	if event is InputEventKey and _handle_hotkeys(event as InputEventKey):
		get_viewport().set_input_as_handled(); return
	if event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed and _is_live_play_phase(sim.phase) and not panel_deck.is_any_panel_open():
			if _apply_contract_input(true, jb.button_index): get_viewport().set_input_as_handled(); return
			if jb.button_index == JOY_BUTTON_LEFT_SHOULDER: sim.request_echo_clone(); get_viewport().set_input_as_handled(); return
	if panel_deck.is_any_panel_open(): return
	if _is_live_play_phase(sim.phase) and _is_action_just_pressed_event(event, "deploy_echo_clone"):
		sim.request_echo_clone(); get_viewport().set_input_as_handled(); return
	if _charge_held and InputMap.has_action("swing") and event.is_action_released("swing"):
		_release_charge_swing(); get_viewport().set_input_as_handled(); return
	if _is_live_play_phase(sim.phase):
		if _is_action_just_pressed_event(event, "jump"):
			_try_skip_cinematic(); sim.request_jump(); get_viewport().set_input_as_handled(); return
		if _is_action_just_pressed_event(event, "dash"):
			_try_skip_cinematic(); sim.request_dash(); get_viewport().set_input_as_handled(); return
	if _input_lock_timer > 0.0: return
	match sim.phase:
		VoxelTypes.GamePhase.SERVE:
			if _is_action_just_pressed_event(event, "serve") or _is_action_just_pressed_event(event, "swing"):
				launch_serve(); get_viewport().set_input_as_handled()
		VoxelTypes.GamePhase.PLAYING:
			if _is_action_just_pressed_event(event, "swing"):
				_try_skip_cinematic(); _charge_held = true; sim.set_charge_held(true); get_viewport().set_input_as_handled()
		VoxelTypes.GamePhase.STAGE_CLEAR:
			if _is_action_just_pressed_event(event, "serve"):
				_on_next_stage_requested(); get_viewport().set_input_as_handled()


func _handle_hotkeys(ke: InputEventKey) -> bool:
	if not ke.pressed or ke.echo: return false
	match ke.keycode:
		KEY_F1: _switch_tempo_live(VoxelTypes.TempoPreset.FAST); return true
		KEY_F2: _switch_tempo_live(VoxelTypes.TempoPreset.BALANCED); return true
		KEY_F3: _switch_tempo_live(VoxelTypes.TempoPreset.DELIBERATE); return true
	if sim.phase == VoxelTypes.GamePhase.TITLE: return false
	match ke.keycode:
		KEY_F4: _toggle_foreman_report(); return true
		KEY_F5: _toggle_xray_mode(); return true
		KEY_F6: _toggle_collapse_replay(); return true
		KEY_F7: _toggle_evolution_panel(); return true
		KEY_F8: _toggle_prestige_panel(); return true
		KEY_F9: _toggle_museum_panel(); return true
		KEY_F10: _toggle_trials_panel(); return true
		KEY_F11: panel_deck.toggle_trailer_mode(arena, hud, sim, _paused); _update_mouse_capture(); return true
	if not _is_live_play_phase(sim.phase) or panel_deck.is_any_panel_open(): return false
	if ke.keycode == KEY_P: _set_photo_mode(not _photo_mode); return true
	if _apply_contract_input(false, ke.keycode): return true
	if ke.keycode == KEY_Q or ke.keycode == KEY_F: sim.request_echo_clone(); return true
	if ke.keycode >= KEY_1 and ke.keycode <= KEY_5: sim.request_select_element(ke.keycode - KEY_0); return true
	return false


func _apply_contract_input(is_joypad: bool, code: int) -> bool:
	var res: Dictionary = panel_deck.handle_contract_input(hud, is_joypad, code)
	if not bool(res.get("handled", false)): return false
	var act: String = str(res.get("action", ""))
	if act == "accept": _on_contract_accept(str(res.get("id", "")))
	elif act == "skip": _on_contract_skip()
	return true


func _physics_process(delta: float) -> void:
	if _input_lock_timer > 0.0: _input_lock_timer = maxf(0.0, _input_lock_timer - delta)
	if _paused or _photo_mode or _clubhouse_3d_mode or panel_deck.stage_editor_open or sim == null: return
	if not sim.is_replay_playing(): _poll_movement_look_and_bunt(delta)
	var events: Array[Dictionary] = step_simulation(minf(delta, 1.0 / 30.0))
	if not events.is_empty(): _pending_events.append_array(events)
	if sim.grid_rebuilt and arena != null:
		arena.setup_from_sim(sim); sim.grid_rebuilt = false


func _process(delta: float) -> void:
	if sim == null: return
	if sim.grid_rebuilt and arena != null:
		arena.setup_from_sim(sim); sim.grid_rebuilt = false
	if panel_deck.stage_editor_open and arena != null:
		panel_deck.step_stage_editor(delta, arena); return
	if _clubhouse_3d_mode and arena != null:
		PanelDeckCoordinatorScript.step_clubhouse_3d(delta, sim, arena, hud, _clubhouse_look_delta)
		_clubhouse_look_delta = Vector2.ZERO
		return
	if _photo_mode and arena != null:
		var pm := Vector3(float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)), float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q)), float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
		arena.step_photo_camera(delta, pm, _photo_look_delta, Input.is_key_pressed(KEY_SHIFT))
		_photo_look_delta = Vector2.ZERO
		return
	if _paused:
		if _pause_synced and _pending_events.is_empty(): return
		_pause_synced = true
	var render_dt: float = 0.0 if _paused else delta
	persistence.tick_autosave(sim, _get_steam_bridge(), delta, _paused, _is_headless)
	if arena != null:
		arena.sync_from_sim(sim, _pending_events, render_dt)
		if panel_deck.trailer_mode: arena.step_trailer_camera(render_dt, sim)
		if arena.audio != null:
			arena.audio.sync_music_state(sim.phase, sim.combo, sim.economy != null and not sim.economy.active_frenzies.is_empty(), sim.boss != null and sim.boss.is_active(), render_dt)
	if hud != null:
		hud.update_from_sim(sim, _pending_events)
		hud.update_floating_popups(get_viewport().get_camera_3d(), render_dt)
	panel_deck.sync_batting_cage(sim, mode_ctrl)
	if not _pending_events.is_empty(): _pending_events.clear()


func start_new_run() -> void:
	if sim == null: return
	if not mode_ctrl.is_career_mode():
		mode_ctrl.exit_to_career(sim)
		if hud != null: hud.set_daily_status(false)
	panel_deck.close_all_panels_silent(sim, _paused)
	_cancel_charge_input()
	sim.high_score = maxi(sim.high_score, _steam_load_high_score())
	sim.start_new_run()
	_reset_view_from_sim(true)


func launch_serve() -> void:
	if sim != null: _push_aim_to_sim(); sim.launch_serve(); _update_mouse_capture()


func load_stage(index: int) -> void:
	if sim == null: return
	sim.load_incremental_stage(index, sim.economy.plot_tier_unlocked if sim.economy != null else 0, sim.material_tier, false)
	_reset_view_from_sim(false)


func next_stage() -> void:
	if sim == null: return
	sim.next_stage()
	_reset_view_from_sim(true)


func exit_temporary_mode() -> bool:
	if sim == null or mode_ctrl == null or mode_ctrl.is_career_mode(): return false
	mode_ctrl.exit_to_career(sim)
	if hud != null: hud.set_daily_status(false)
	_reset_view_from_sim(false)
	return true


func reconcile_cloud_after_mode_exit() -> Dictionary:
	if sim == null or persistence == null: return {"loaded": false, "source": "none"}
	var lres: Dictionary = persistence.reconcile_cloud_after_mode_exit(sim, _get_steam_bridge())
	panel_deck.apply_loaded_m4_settings(sim, lres.get("settings", {}))
	panel_deck.apply_m4_economy_settings(sim, hud, arena)
	if hud != null: hud.set_daily_status(false)
	_reset_view_from_sim(false)
	return lres


func step_simulation(dt: float) -> Array[Dictionary]:
	if sim == null: return []
	var events: Array[Dictionary] = sim.step(dt)
	if not events.is_empty():
		_handle_sim_events(events)
		for ev: Dictionary in events:
			var et: String = str(ev.get("type", ""))
			if et == "mastery_trial_complete":
				if mode_ctrl.complete_mastery_trial_and_exit(sim, str(ev.get("trial_id", ""))):
					_save_incremental_state(); _reset_view_from_sim(false)
			elif et == "mastery_trial_failed":
				exit_temporary_mode()
	_check_incremental_milestones()
	if replay_session != null and replay_session.poll_playback_finished(sim):
		if arena != null: arena.setup_from_sim(sim); sim.grid_rebuilt = false
		if hud != null: hud.trigger_callout("REPLAY COMPLETE", Color(0.7, 0.85, 1.0), 4, 1.2)
		panel_deck.refresh_shop_drawer(sim)
		_update_mouse_capture()
	if sim.phase != _last_phase:
		_last_phase = sim.phase
		_update_mouse_capture()
		if sim.phase != VoxelTypes.GamePhase.PLAYING and sim.phase != VoxelTypes.GamePhase.TITLE and sim.phase != VoxelTypes.GamePhase.EXPANDING:
			_input_lock_timer = PHASE_INPUT_LOCK
	return events


func _reset_view_from_sim(lock_input: bool) -> void:
	_aim_yaw = 0.0; _aim_pitch = 0.08
	_push_aim_to_sim()
	_pending_events.clear()
	if lock_input: _input_lock_timer = PHASE_INPUT_LOCK
	_last_phase = sim.phase
	_update_mouse_capture()
	if arena != null: arena.setup_from_sim(sim); sim.grid_rebuilt = false
	if hud != null: hud.set_temporary_mode(not mode_ctrl.is_career_mode()); hud.update_from_sim(sim, [])
	panel_deck.on_stage_loaded_intro(sim, arena, hud, mode_ctrl.is_career_mode())
	PanelDeckCoordinatorScript.check_demo_cap_banner(sim, hud)
	panel_deck.refresh_shop_drawer(sim)


func _poll_movement_look_and_bunt(delta: float) -> void:
	var is_playing: bool = sim.phase == VoxelTypes.GamePhase.PLAYING or sim.phase == VoxelTypes.GamePhase.EXPANDING
	if (not is_playing and sim.phase != VoxelTypes.GamePhase.SERVE) or panel_deck.is_any_panel_open():
		sim.set_move_input(Vector2.ZERO)
		if sim.bunt_held: sim.set_bunt(false)
		_cancel_charge_input()
		return
	if _charge_held and InputMap.has_action("swing") and not Input.is_action_pressed("swing"):
		_release_charge_swing()
	var move_2d: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back") if _has_move_actions else Vector2.ZERO
	var lstick := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if lstick.length_squared() > GAMEPAD_DEADZONE * GAMEPAD_DEADZONE: move_2d += lstick
	sim.set_move_input(move_2d)
	var rstick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	var rmag_sq: float = rstick.length_squared()
	if rmag_sq > GAMEPAD_DEADZONE * GAMEPAD_DEADZONE:
		var rmag: float = sqrt(rmag_sq)
		var scaled: float = minf(1.0, (rmag - GAMEPAD_DEADZONE) / (1.0 - GAMEPAD_DEADZONE))
		var rdir: Vector2 = rstick / rmag
		_aim_yaw = clampf(_aim_yaw - rdir.x * scaled * _gamepad_look_speed * delta, -AIM_YAW_MAX_RAD, AIM_YAW_MAX_RAD)
		_aim_pitch = clampf(_aim_pitch + rdir.y * scaled * _gamepad_look_speed * 0.78 * delta * (1.0 if _invert_y else -1.0), AIM_PITCH_MIN_RAD, AIM_PITCH_MAX_RAD)
	_push_aim_to_sim()
	var bunt_pressed: bool = is_playing and _has_bunt_action and Input.is_action_pressed("bunt")
	if bunt_pressed != sim.bunt_held: sim.set_bunt(bunt_pressed)


func _release_charge_swing() -> void:
	_charge_held = false
	if sim != null: sim.set_charge_held(false)


func _cancel_charge_input() -> void:
	if _charge_held: _release_charge_swing()


func _push_aim_to_sim() -> void:
	if sim == null: return
	var cos_p: float = cos(_aim_pitch)
	var fallback_dir := Vector3(-sin(_aim_yaw) * cos_p, sin(_aim_pitch), -cos(_aim_yaw) * cos_p).normalized()
	sim.set_aim(_aim_yaw, _aim_pitch, sim.player.state.pos + Vector3(0.0, 1.55, 0.0) + fallback_dir * 26.0)
	if arena != null: sim.set_aim(_aim_yaw, _aim_pitch, arena.compute_crosshair_world_point(sim))


func _update_mouse_capture() -> void:
	if _is_headless or sim == null: return
	var should_capture: bool = (not _paused and not panel_deck.is_any_panel_open() and not panel_deck.stage_editor_open and not panel_deck.trailer_mode and (_photo_mode or _clubhouse_3d_mode or _is_live_play_phase(sim.phase)))
	if should_capture != _mouse_captured:
		_mouse_captured = should_capture
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if should_capture else Input.MOUSE_MODE_VISIBLE)


func _apply_look_settings(cfg: Dictionary) -> void:
	_look_sensitivity = clampf(float(cfg.get("look_sensitivity", 0.0028)), 0.001, 0.008)
	_gamepad_look_speed = clampf(float(cfg.get("gamepad_look_speed", 2.6)), 0.8, 6.0)
	_invert_y = bool(cfg.get("invert_y", false))


func _toggle_shop() -> void:
	if not panel_deck.is_shop_open(): _cancel_charge_input()
	panel_deck.toggle_shop(sim, hud, arena, _settings_mgr, _paused); _update_mouse_capture()
func _toggle_foreman_report() -> void:
	if not panel_deck.is_foreman_open(): _cancel_charge_input()
	panel_deck.toggle_foreman(sim, hud, _paused); _update_mouse_capture()
func _toggle_evolution_panel() -> void:
	if not panel_deck.is_evolution_open(): _cancel_charge_input()
	panel_deck.toggle_evolution(sim, hud, _paused); _update_mouse_capture()
func _toggle_prestige_panel() -> void:
	if not panel_deck.is_prestige_open(): _cancel_charge_input()
	panel_deck.toggle_prestige(sim, hud, _paused); _update_mouse_capture()
func _toggle_museum_panel() -> void:
	if not panel_deck.is_museum_open(): _cancel_charge_input()
	panel_deck.toggle_museum(sim, hud, _get_steam_bridge(), _paused); _update_mouse_capture()
func _toggle_trials_panel() -> void:
	if not panel_deck.is_trials_open(): _cancel_charge_input()
	panel_deck.toggle_trials(sim, hud, _paused); _update_mouse_capture()
func _on_shop_closed() -> void:
	panel_deck.on_panel_closed(true, sim, hud, arena, _paused); _update_mouse_capture()
func _on_modal_panel_closed() -> void:
	panel_deck.on_panel_closed(false, sim, hud, arena, _paused); _update_mouse_capture()
func _open_panel_by_id(panel_id: String) -> void:
	if _paused or sim == null or sim.phase == VoxelTypes.GamePhase.TITLE or panel_id == panel_deck.get_active_panel_id(): return
	match panel_id:
		"shop": _toggle_shop()
		"foreman": _toggle_foreman_report()
		"evolve": _toggle_evolution_panel()
		"prestige": _toggle_prestige_panel()
		"museum": _toggle_museum_panel()
		"trials": _toggle_trials_panel()


func _on_upgrade_bought(id: String, mode: int) -> void:
	if _career_ok() and panel_deck.do_upgrade_bought(sim, arena, _get_steam_bridge(), id, mode): _save_incremental_state()
func _on_ascend_requested() -> void:
	if _career_ok(): panel_deck.request_ascend(sim, arena, persistence, _settings_mgr, _get_steam_bridge(), _is_headless)
func _on_ascend_confirmed() -> void:
	if _career_ok(): panel_deck.do_ascend(sim, arena, persistence, _get_steam_bridge(), _is_headless)
func _on_farm_tier_toggled(_farm: bool) -> void: _save_incremental_state()


func _check_incremental_milestones() -> void:
	PanelDeckCoordinatorScript.check_incremental_milestones(sim, _get_steam_bridge(), mode_ctrl.can_persist_career())


func _handle_sim_events(events: Array[Dictionary]) -> void:
	if PanelDeckCoordinatorScript.dispatch_sim_events(events, sim, arena, _get_steam_bridge(), mode_ctrl.can_persist_career()):
		_save_incremental_state()


func _on_play_requested() -> void:
	_set_paused(false)
	if _boot_continue_pending and sim != null:
		_boot_continue_pending = false
		sim.sync_after_load()
		_reset_view_from_sim(true)
		panel_deck.show_offline_newspaper(hud, sim, persistence.consume_pending_offline_banner())
		_save_incremental_state()
	else:
		start_new_run()


func _on_next_stage_requested() -> void: _set_paused(false); next_stage()
func _on_restart_requested() -> void:
	_set_paused(false)
	if not mode_ctrl.is_career_mode(): exit_temporary_mode(); return
	start_new_run()
func _open_guide(page: int) -> void: _set_paused(true); settings_menu.select_page(page)
func _on_toggle_pause() -> void: _set_paused(not _paused)
func _on_resume_requested() -> void: _set_paused(false)
func _exit_photo_mode() -> void: _set_photo_mode(false)
func _on_contract_accept(cid: String) -> void:
	if sim != null and sim.accept_contract(cid): _steam_rumble(0.24, 0.42, 0.08, 2)
func _on_contract_skip() -> void:
	if sim != null: sim.skip_contract()


func _on_quit_requested() -> void:
	if persistence != null: persistence.on_app_close(sim, _get_steam_bridge(), _is_headless)
	if sim != null and sim.score > 0 and mode_ctrl.can_persist_career(): _sync_high_score(sim.score, true)
	get_tree().quit()


func _set_paused(paused: bool) -> void:
	if paused: panel_deck.close_all_panels_silent(sim, _paused)
	_paused = paused; _pause_synced = false
	if _paused: _cancel_charge_input()
	_update_mouse_capture()
	panel_deck.sync_pause_ui(_paused, sim, hud)


func _career_ok() -> bool:
	return sim != null and mode_ctrl.can_modify_career_loadout()
func _on_evolution_unlock_requested(id: String) -> void:
	if _career_ok() and panel_deck.do_evolution_unlock(sim, hud, _get_steam_bridge(), id, _paused):
		if arena != null and arena.audio != null: arena.audio.play_organ_riff()
		_save_incremental_state()
func _on_evolution_select_requested(id: String) -> void:
	if _career_ok() and panel_deck.do_evolution_select(sim, id): _save_incremental_state()
func _on_prestige_node_buy_requested(id: String) -> void:
	if _career_ok() and panel_deck.do_prestige_buy(sim, arena, _get_steam_bridge(), id): _save_incremental_state()
func _on_prestige_respec_requested() -> void:
	if _career_ok() and panel_deck.do_prestige_respec(sim, hud): _save_incremental_state()
func _on_foreman_config_changed(cfg: Dictionary) -> void:
	if _career_ok() and panel_deck.do_foreman_config(sim, cfg): _save_incremental_state()
func _on_equip_item_requested(id: String) -> void:
	if _career_ok() and panel_deck.do_equip_item(sim, id, _paused): _save_incremental_state()
func _on_unequip_slot_requested(slot: String) -> void:
	if _career_ok() and panel_deck.do_unequip_slot(sim, slot, _paused): _save_incremental_state()
func _on_character_unlock_requested(id: String) -> void:
	if _career_ok() and panel_deck.do_character_unlock(sim, arena, _get_steam_bridge(), id, _paused): _save_incremental_state()
func _on_character_select_requested(id: String) -> void:
	if _career_ok() and panel_deck.do_character_select(sim, _get_steam_bridge(), id): _save_incremental_state()


func _on_play_sample_vox_requested() -> void:
	if sim != null:
		_apply_custom_vox_load_result(mode_ctrl.enter_custom_vox_bytes(sim, CustomStageLoaderScript.create_sample_custom_vox_bytes(), "Workshop Sample Fortress"))


func _on_play_custom_vox_path_requested(path: String) -> void:
	if sim != null: _apply_custom_vox_load_result(mode_ctrl.enter_custom_vox_path(sim, path))


func _apply_custom_vox_load_result(res: Dictionary) -> void:
	if not bool(res.get("ok", false)):
		if museum_panel != null: museum_panel.set_workshop_status(false, "Load failed: %s" % str(res.get("error", "invalid .vox")))
		return
	panel_deck.close_all_panels_silent(sim, _paused)
	_reset_view_from_sim(false)
	if hud != null: hud.trigger_callout("CUSTOM .VOX STAGE LOADED!", Color(1.0, 0.82, 0.24), 6, 2.0)


func _start_daily_challenge() -> void:
	if sim == null: return
	_set_paused(false)
	panel_deck.close_all_panels_silent(sim, _paused)
	var info: Dictionary = mode_ctrl.enter_daily(sim)
	if hud != null: hud.set_daily_status(true, str(info.get("date_utc", "")))
	_reset_view_from_sim(false)


func _exit_daily_challenge() -> void: exit_temporary_mode()


func _on_trial_start_requested(trial_id: String) -> void:
	if sim == null: return
	_set_paused(false); panel_deck.close_all_panels_silent(sim, _paused)
	var res: Dictionary = mode_ctrl.enter_mastery_trial(sim, trial_id)
	if not bool(res.get("ok", false)):
		if hud != null: hud.trigger_callout("ASCEND 1x TO UNLOCK TRIALS!", Color(1.0, 0.45, 0.25), 5, 1.5)
		return
	_reset_view_from_sim(false)
	if hud != null: hud.trigger_callout("TRIAL: %s!" % str(res.get("name", trial_id)).to_upper(), Color(1.0, 0.82, 0.24), 6, 2.0)


func _on_trial_exit_requested() -> void:
	panel_deck.close_all_panels_silent(sim, _paused)
	if exit_temporary_mode() and hud != null:
		hud.trigger_callout("TRIAL ABANDONED — CAREER RESTORED", Color(0.7, 0.85, 1.0), 5, 1.5)


func _on_clubhouse_3d_requested() -> void: _set_clubhouse_3d_mode(true)
func _on_batting_cage_requested() -> void:
	if sim == null or mode_ctrl == null: return
	_set_paused(false); _cancel_charge_input(); panel_deck.close_all_panels_silent(sim, _paused); mode_ctrl.enter_batting_cage(sim, 0); _reset_view_from_sim(false)
func _on_open_stage_editor_requested() -> void:
	_cancel_charge_input(); panel_deck.open_stage_editor(sim, arena, hud, _paused); _update_mouse_capture()
func _on_ed_test() -> void:
	if sim == null or panel_deck.stage_editor_session == null: return
	var r: Dictionary = mode_ctrl.enter_editor_test(sim, panel_deck.stage_editor_session.export_vox_bytes(), panel_deck.stage_editor_session.stage_name)
	if not bool(r.get("ok", false)): stage_editor_ui.set_status(false, str(r.get("error", "Add >=1 Core (#250)"))); return
	panel_deck.close_stage_editor(arena, hud); _reset_view_from_sim(false)
func _on_ed_exit() -> void:
	panel_deck.close_stage_editor(arena, hud); _update_mouse_capture()


func _set_clubhouse_3d_mode(enabled: bool) -> void:
	if arena == null or sim == null or _clubhouse_3d_mode == enabled: return
	_clubhouse_3d_mode = enabled; _clubhouse_look_delta = Vector2.ZERO
	if enabled:
		_cancel_charge_input(); panel_deck.close_all_panels_silent(sim, _paused)
		mode_ctrl.enter_clubhouse_sandbox(sim)
		arena.set_clubhouse_3d_mode(true, sim)
		PanelDeckCoordinatorScript.set_clubhouse_dps_hud(hud, true, sim.dps_dummy.get_snapshot())
	else:
		arena.set_clubhouse_3d_mode(false, sim)
		PanelDeckCoordinatorScript.set_clubhouse_dps_hud(hud, false)
		exit_temporary_mode()
	_update_mouse_capture()


func _toggle_xray_mode() -> void: panel_deck.do_toggle_xray(arena, hud)
func _toggle_collapse_replay() -> void:
	if panel_deck.do_toggle_replay(sim, replay_session, arena, hud): _update_mouse_capture()


func _set_photo_mode(enabled: bool) -> void:
	if arena == null or sim == null or _photo_mode == enabled: return
	_photo_mode = enabled; _photo_look_delta = Vector2.ZERO
	if _photo_mode: _cancel_charge_input(); panel_deck.close_all_panels_silent(sim, _paused)
	arena.set_photo_mode(_photo_mode)
	if hud != null: hud.set_photo_mode(_photo_mode)
	_update_mouse_capture()


func _save_photo_screenshot() -> void:
	PanelDeckCoordinatorScript.save_photo_screenshot(get_viewport(), hud, _is_headless)


func _try_skip_cinematic() -> void:
	if arena != null: arena.skip_active_cinematic()


func _on_hide_contract_offers_toggled(h: bool) -> void:
	if panel_deck.set_hide_contract_offers(sim, h): _save_incremental_state()
func _on_damage_density_changed(d: int) -> void:
	if panel_deck.set_damage_density(sim, hud, d): _save_incremental_state()
func _on_camera_shake_changed(s: float) -> void:
	if panel_deck.set_camera_shake(sim, arena, s): _save_incremental_state()
func _on_colorblind_toggled(e: bool) -> void:
	if panel_deck.set_colorblind(sim, hud, arena, e): _save_incremental_state()
func _on_cinematics_toggled(e: bool) -> void:
	if panel_deck.set_cinematics(sim, arena, e): _save_incremental_state()
func _on_cosmetic_trail_selected(tid: String) -> void:
	if panel_deck.set_cosmetic_trail(sim, arena, tid): _save_incremental_state()
func _on_save_export_requested() -> void: panel_deck.handle_save_export(sim, persistence, _is_headless)
func _on_save_import_confirmed(encoded: String) -> void:
	if panel_deck.handle_save_import(sim, hud, arena, persistence, _get_steam_bridge(), encoded): _reset_view_from_sim(false)


func _on_settings_changed(cfg: Dictionary) -> void:
	_apply_look_settings(cfg)
	if sim != null:
		var cfg_tempo: int = int(cfg.get("gameplay_tempo", sim.tempo_preset))
		if cfg_tempo != sim.tempo_preset: sim.set_tempo_preset(cfg_tempo)
	if arena != null:
		arena.apply_graphics_settings(cfg)
		if arena.audio != null: arena.audio.set_music_volume_linear(float(cfg.get("music_vol", 0.65)))


func _switch_tempo_live(preset: int) -> void:
	if sim == null: return
	sim.set_tempo_preset(preset)
	var settings_node := _get_settings_manager()
	if settings_node != null: settings_node.set_setting("gameplay_tempo", sim.tempo_preset, true)
	if hud != null and sim.tempo != null: hud.show_tempo_toast(sim.tempo.code, sim.tempo.label, sim.tempo_preset)


func _on_achievement_unlocked(id: String) -> void:
	if hud != null: hud.show_achievement_toast(id)
func _save_incremental_state() -> void:
	if persistence != null: persistence.save_career(sim, _get_steam_bridge(), false, _is_headless)
func _is_live_play_phase(p: int) -> bool:
	return p == VoxelTypes.GamePhase.SERVE or p == VoxelTypes.GamePhase.PLAYING or p == VoxelTypes.GamePhase.EXPANDING
func _is_action_just_pressed_event(ev: InputEvent, act: String) -> bool:
	if not InputMap.has_action(act): return false
	return (ev.is_action_pressed(act, false) and Input.is_action_just_pressed(act)) if ev is InputEventJoypadMotion else ev.is_action_pressed(act, false)
func _get_settings_manager() -> SettingsManagerScript:
	if not is_instance_valid(_settings_mgr): _settings_mgr = get_node_or_null("/root/SettingsManager") as SettingsManagerScript
	return _settings_mgr
func _get_steam_bridge() -> SteamBridgeScript:
	if not is_instance_valid(_steam_bridge): _steam_bridge = get_node_or_null("/root/SteamBridge") as SteamBridgeScript
	return _steam_bridge
func _steam_load_high_score() -> int:
	var s := _get_steam_bridge(); return s.load_high_score() if s != null else 0
func _sync_high_score(sc: int, lb: bool) -> void: PanelDeckCoordinatorScript.sync_high_score(sim, _get_steam_bridge(), sc, lb)
func _steam_unlock(id: String) -> void:
	var s := _get_steam_bridge(); if s != null: s.unlock_achievement(id)
func _steam_rumble(w: float, st: float, d: float, p: int = 1) -> void:
	var s := _get_steam_bridge(); if s != null: s.trigger_rumble(w, st, d, p)
func _steam_blast_rumble(i: float) -> void:
	var s := _get_steam_bridge(); if s != null: s.trigger_blast_rumble(i)
