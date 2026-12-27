extends RefCounted

const Notifications := preload("res://scripts/ui/hud_notifications.gd")

enum Density { MINIMAL, STANDARD, DETAILED, CINEMATIC }

var density := Density.STANDARD
var scrap_header: Control
var activity_row: Control
var stage_panel: Control
var fever_panel: Control
var ball_panel: Control


func bind(hud: CanvasLayer) -> void:
	var mgr := hud.get_node_or_null("/root/SettingsManager")
	if mgr != null:
		apply_settings(mgr.get_settings())
		mgr.settings_changed.connect(apply_settings)


func apply_settings(cfg: Dictionary) -> void:
	density = clampi(int(cfg.get("hud_density", Density.STANDARD)), Density.MINIMAL, Density.CINEMATIC)


func sync(h, sim: GameSim, live: bool, events: Array[Dictionary]) -> void:
	var detailed := density == Density.DETAILED
	var cinematic := density == Density.CINEMATIC
	var minimal := density == Density.MINIMAL
	var docked: bool = h._shop_open_state
	var combat: bool = not docked and not h._mgr_mode
	var n: Notifications = h.get_notifications()
	n.cinematic_hud = cinematic
	n.minimal_hud = minimal
	n.set_docked(docked)
	n.sync_priority()
	var headline: bool = n.stage_message_active() or n._summary_active or n._unlock_active
	var busy: bool = h._focus_blocked or h._photo_mode or docked or headline
	var in_baseball: bool = sim != null and sim.batting_cage != null and sim.batting_cage.active and sim.batting_cage.activity != 2
	var help: bool = not cinematic and not minimal and not busy and not in_baseball
	var c: Dictionary = h._c
	h._shop_btn.visible = not docked and not in_baseball
	h._xh_root.visible = combat and live and not busy
	h._top_bar.visible = not in_baseball and not h._photo_mode and sim.phase != VoxelTypes.GamePhase.TITLE and (not cinematic or docked)
	h._popups.visible = not in_baseball and not cinematic and not h._photo_mode and not headline
	h._contract_card.visible = not in_baseball and not cinematic and not minimal and not h._photo_mode and not headline
	if in_baseball:
		n.hide_stage_banner(true)
	h._onboarding.update_from_sim(sim, events, live, in_baseball or not help, false, h._mgr_mode)
	var guide: bool = h._onboarding.is_guide_visible()
	n.set_guide_visible(guide)
	var fighting := sim.phase == VoxelTypes.GamePhase.PLAYING and (sim.active_ball_count > 0 or sim.combo >= 2)
	h._contract_card.update_from_snapshot(sim.contracts.get_ui_snapshot() if sim.contracts != null else {}, live, docked, fighting or (docked and not detailed), guide or in_baseball)
	h._overlays.sync_serve_hint(not in_baseball and help and combat and not n._callout_active, guide)
	h._overlays._sweet_cue.visible = combat and not cinematic and not busy and h._overlays._last_sweet_cue == 1
	Notifications.sync_pinned_tracker(h._pin_refs, sim.economy, not in_baseball and live and help and not guide and not h._temp_mode)
	h._overlays.sync_boss_and_modifier(sim.get_boss_snapshot(), sim.get_active_modifier(), live, in_baseball or busy or cinematic)
	scrap_header.visible = detailed and not docked
	h._scrap_rate_val.visible = not minimal and (detailed or (sim.economy != null and sim.economy.ema_scrap_per_sec > 0.0))
	stage_panel.visible = detailed and not docked and not headline
	h._structure_label.visible = detailed and not docked
	ball_panel.visible = combat and (detailed or int(c.get("mb", 1)) > 1)
	fever_panel.visible = not minimal and not docked and (detailed or int(c.get("rt", 10)) > 10)
	h._tempo_panel.visible = detailed and combat
	h._dash_panel.visible = combat and (detailed or int(c.get("dt", 0)) > 0)
	h._elem_panel.visible = combat and (detailed or int(c.get("el", 0)) > 0)
	h._weapon_panel.visible = combat and (detailed or sim.meteor_active or sim.sweet_spot_streak > 0)
	h._mode_btn.visible = not minimal or h._mgr_mode or docked
	h._spd_btn.visible = detailed or bool(c.get("speed_up", false)) or (docked and bool(c.get("speed_unlocked", false)))
	h._loaner_panel.visible = not minimal and not docked and int(c.get("ln_s", 0)) > 0
	activity_row.visible = not minimal and not docked
