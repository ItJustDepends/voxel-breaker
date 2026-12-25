class_name HudOverlays
extends Control

const Club := preload("res://scripts/ui/clubhouse.gd")

## Manages full-screen overlays, boss/modifier/daily/photo bars, and live play cues
## for HudController: Title Screen hero card, Stage-Clear/End overlays, Boss Health bar,
## Stage Modifier badge, Sweet-Spot cue, and Serve prompt.
## Delegates all transient banners, callouts, and toasts to child HudNotifications.
## Zero per-frame StyleBox or Node allocations.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const CurrencyLedgerScript := preload("res://scripts/incremental/currency_ledger.gd")
const FloatingPopupsScript := preload("res://scripts/ui/floating_popups.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const HudNotificationsScript := preload("res://scripts/ui/hud_notifications.gd")

signal play_requested
signal daily_challenge_requested
signal exit_daily_requested
signal photo_screenshot_requested
signal photo_exit_requested
signal next_stage_requested
signal restart_requested
signal settings_requested
signal guide_requested(page: int)

const COL_BG_MODAL := Club.NAVY
const COL_BORDER := Color(0.24, 0.44, 0.68, 0.76)
const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_RED := Color(1.0, 0.28, 0.32, 1.0)
const COL_TEXT := Color(0.96, 0.97, 1.0, 1.0)
const COL_MUTED := Color(0.65, 0.75, 0.88, 1.0)

const ACHIEVEMENT_NAMES: Dictionary = HudNotificationsScript.ACHIEVEMENT_NAMES

var _notifications: HudNotificationsScript

var _sweet_cue: PanelContainer
var _served := false
var _serve_prompt: PanelContainer
var _serve_label: Label
var _pulse_time: float = 0.0

# Full-screen Modals & Status Bars
var _title_overlay: ColorRect
var _title_play_btn: Button
var _title_daily_btn: Button
var _steam_status_dot: Panel
var _steam_status_label: Label
var _daily_wrap: CenterContainer
var _daily_lbl: Label
var _photo_wrap: CenterContainer
var _photo_lbl: Label
var _boss_wrap: CenterContainer
var _boss_name_lbl: Label
var _boss_phase_lbl: Label
var _boss_comp_lbl: Label
var _boss_bar_fill: ColorRect
var _boss_mech_lbl: Label
var _boss_weak_lbl: Label
var _boss_weak_open: bool = false
var _boss_last_sig: String = ""
var _mod_wrap: CenterContainer
var _mod_dot: ColorRect
var _mod_lbl: Label
var _mod_last_id: String = ""

var _stage_clear_overlay: ColorRect
var _clear_subtitle: Label
var _clear_stats: Label
var _next_stage_btn: Button

var _end_overlay: ColorRect
var _end_card: PanelContainer
var _end_title: Label
var _end_subtitle: Label
var _end_stats: Label
var _play_again_btn: Button

# Cached StyleBoxFlats
var _sb_end_red: StyleBoxFlat
var _sb_end_gold: StyleBoxFlat
var _sb_steam_online: StyleBoxFlat
var _sb_steam_offline: StyleBoxFlat

# Dirty-tracking state
var _last_phase: int = -1
var _last_sweet_cue: int = -1
var _last_end_phase: int = -1
var _last_end_score: int = -1
var _last_end_stage: int = -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sb_end_red = _make_style(COL_BG_MODAL, COL_RED, 14, 2, 36, 30, 12)
	_sb_end_gold = _make_style(COL_BG_MODAL, COL_GOLD, 14, 2, 36, 30, 12)
	_sb_steam_online = _make_style(COL_GREEN, Color.TRANSPARENT, 6, 0, 0, 0)
	_sb_steam_offline = _make_style(COL_MUTED, Color.TRANSPARENT, 6, 0, 0, 0)
	_build_cues()
	_build_daily_and_photo_bars()
	_build_boss_and_modifier_bars()
	_build_title_overlay()
	_build_stage_clear_overlay()
	_build_end_overlay()
	_notifications = HudNotificationsScript.new()
	_notifications.name = "HudNotifications"
	add_child(_notifications)
	refresh_steam_status()


func _process(delta: float) -> void:
	_pulse_time += delta

	if _boss_weak_open and _boss_weak_lbl != null and _boss_weak_lbl.visible:
		var wp: float = 0.70 + 0.30 * sin(_pulse_time * 9.0)
		_boss_weak_lbl.modulate = Color(1.0, wp, 0.25, 1.0)

	if _served and _serve_prompt.visible:
		_serve_prompt.modulate.a = maxf(0.0, _serve_prompt.modulate.a - 5.0 * delta)
		if _serve_prompt.modulate.a <= 0.0:
			_serve_prompt.visible = false
	if _notifications != null:
		_notifications.step_timers(delta)


func sync_serve_hint(allowed: bool, guide_visible: bool) -> void:
	if not allowed or guide_visible:
		_serve_prompt.visible = false
	elif not _served and _last_phase == VoxelTypes.GamePhase.SERVE:
		_serve_prompt.modulate.a = 1.0
		_serve_prompt.visible = true
	elif _last_phase != VoxelTypes.GamePhase.PLAYING:
		_serve_prompt.visible = false


func focus_active_button(phase: int) -> void:
	match phase:
		VoxelTypes.GamePhase.TITLE:
			if _title_play_btn != null and _title_overlay != null and _title_overlay.visible:
				_title_play_btn.call_deferred("grab_focus")
		VoxelTypes.GamePhase.STAGE_CLEAR:
			if _next_stage_btn != null and _stage_clear_overlay != null and _stage_clear_overlay.visible:
				_next_stage_btn.call_deferred("grab_focus")
		VoxelTypes.GamePhase.GAME_OVER, VoxelTypes.GamePhase.VICTORY:
			if _play_again_btn != null and _end_overlay != null and _end_overlay.visible:
				_play_again_btn.call_deferred("grab_focus")


func refresh_steam_status() -> void:
	if _steam_status_label == null:
		return
	var steam_node := get_node_or_null("/root/SteamBridge") as SteamBridgeScript
	var online: bool = steam_node.steam_available if steam_node != null else false
	var status_text: String = steam_node.get_status_text() if steam_node != null else "OFFLINE MODE"
	_steam_status_label.text = status_text
	_steam_status_dot.add_theme_stylebox_override("panel", _sb_steam_online if online else _sb_steam_offline)


func show_achievement_toast(achievement_id: String) -> void:
	if _notifications != null:
		_notifications.show_achievement_toast(achievement_id)


func set_colorblind_mode(enabled: bool) -> void:
	if _notifications != null:
		_notifications.set_colorblind_mode(enabled)


func show_offline_banner(seconds: float, scrap_earned: float, breakdown: Dictionary = {}) -> void:
	if _notifications != null:
		_notifications.show_offline_banner(seconds, scrap_earned, breakdown)


func show_stage_summary(ev: Dictionary) -> void:
	if _notifications != null:
		_notifications.show_stage_summary(ev)


func show_currency_unlock_banner(display_name: String, icon_id: String, desc: String, accent: Color = COL_GOLD) -> void:
	if _notifications != null:
		_notifications.show_currency_unlock_banner(display_name, icon_id, desc, accent)


func show_stage_banner(stage_num: int, stage_title_upper: String, core_count: int) -> void:
	if _notifications != null:
		_notifications.show_stage_banner(stage_num, stage_title_upper, core_count)


func trigger_callout(text: String, color: Color, priority: int = 1, duration: float = 0.95) -> void:
	if _notifications != null:
		_notifications.trigger_callout(text, color, priority, duration)


func handle_event_callout(ev: Dictionary, rem_cores: int, plot_tier: int, popups: FloatingPopupsScript) -> Color:
	if _notifications != null:
		return _notifications.handle_event_callout(ev, rem_cores, plot_tier, popups)
	return Color.TRANSPARENT


func set_daily_status(active: bool, date_utc: String = "") -> void:
	if _daily_wrap == null:
		return
	_daily_wrap.visible = active
	if active:
		var d: String = date_utc.strip_edges()
		_daily_lbl.text = "DAILY · %s · FIXED LOADOUT" % (d if not d.is_empty() else "TODAY")


func set_photo_mode(active: bool, status_text: String = "") -> void:
	if _photo_wrap == null:
		return
	_photo_wrap.visible = active
	if active:
		_photo_lbl.text = status_text if not status_text.is_empty() else "PHOTO MODE  ·  WASD/QE Fly · Shift Fast · F12/Space Save PNG · P/Esc Exit"


func sync_boss_and_modifier(boss_snap: Dictionary, mod_spec: Dictionary, is_live_play: bool, suppressed: bool) -> void:
	if _boss_wrap == null or _mod_wrap == null:
		return
	var b_active: bool = is_live_play and not suppressed and bool(boss_snap.get("active", false))
	if _boss_wrap.visible != b_active:
		_boss_wrap.visible = b_active
	if b_active:
		var b_name: String = str(boss_snap.get("boss_name", "BOSS"))
		var ph: int = int(boss_snap.get("phase", 1))
		var mph: int = maxi(1, int(boss_snap.get("max_phases", 1)))
		var pct: float = clampf(float(boss_snap.get("integrity_pct", 100.0)), 0.0, 100.0)
		var ci: int = int(boss_snap.get("components_intact", 0))
		var ct: int = int(boss_snap.get("components_total", 0))
		var w_open: bool = bool(boss_snap.get("weak_point_open", false))
		var sig: String = "%s|%d|%d|%d|%d|%d|%d" % [b_name, ph, mph, int(round(pct)), ci, ct, 1 if w_open else 0]
		if sig != _boss_last_sig:
			_boss_last_sig = sig
			_boss_name_lbl.text = "BOSS  ·  %s" % b_name.to_upper()
			_boss_phase_lbl.text = "PHASE %d/%d  ·  %d%%" % [ph, mph, int(round(pct))]
			_boss_comp_lbl.text = "SUPPORTS %d/%d" % [ci, ct] if ct > 0 else ""
			_boss_bar_fill.size.x = 440.0 * (pct * 0.01)
			_boss_bar_fill.color = COL_GOLD if w_open else COL_RED.lerp(Color(1.0, 0.56, 0.14), clampf(pct * 0.01, 0.0, 1.0))
			_boss_mech_lbl.text = str(boss_snap.get("mechanic", ""))
			_boss_weak_open = w_open
			_boss_weak_lbl.visible = w_open
	else:
		_boss_weak_open = false

	var mod_id: String = str(mod_spec.get("id", "")) if (not b_active and is_live_play and not suppressed) else ""
	var m_vis: bool = not mod_id.is_empty()
	if _mod_wrap.visible != m_vis:
		_mod_wrap.visible = m_vis
	if m_vis and mod_id != _mod_last_id:
		_mod_last_id = mod_id
		var m_col: Color = mod_spec.get("badge_color", COL_GOLD) as Color
		_mod_dot.color = m_col
		_mod_lbl.text = "MODIFIER: %s  ·  %s" % [str(mod_spec.get("name", mod_id)).to_upper(), str(mod_spec.get("desc", ""))]
		_mod_lbl.add_theme_color_override("font_color", m_col)


func sync_phase_and_cues(
	phase: int,
	sweet_imminent: bool,
	stage_num: int,
	stage_upper: String,
	disp_tot_cores: int,
	stage_changed: bool,
	is_live_play: bool,
	focus_blocked: bool,
	sim: GameSim,
	scrap_val_num: float,
	shards_num: int
) -> void:
	var sweet_i: int = 1 if (phase == VoxelTypes.GamePhase.PLAYING and sweet_imminent) else 0
	if sweet_i != _last_sweet_cue:
		_last_sweet_cue = sweet_i
		_sweet_cue.visible = (sweet_i == 1)

	var phase_changed: bool = (phase != _last_phase)
	if phase_changed:
		var prev_phase: int = _last_phase
		_title_overlay.visible = (phase == VoxelTypes.GamePhase.TITLE)
		if phase == VoxelTypes.GamePhase.TITLE:
			_served = false
		elif phase == VoxelTypes.GamePhase.PLAYING:
			_served = true
		_stage_clear_overlay.visible = (phase == VoxelTypes.GamePhase.STAGE_CLEAR)
		_end_overlay.visible = (phase == VoxelTypes.GamePhase.GAME_OVER or phase == VoxelTypes.GamePhase.VICTORY)
		_last_phase = phase
		if phase == VoxelTypes.GamePhase.TITLE:
			if _notifications != null:
				_notifications.hide_stage_banner(true)
			refresh_steam_status()
		elif phase == VoxelTypes.GamePhase.SERVE or phase == VoxelTypes.GamePhase.EXPANDING:
			var last_s: int = _notifications.last_banner_stage if _notifications != null else -1
			if prev_phase != VoxelTypes.GamePhase.PLAYING or stage_num != last_s:
				if _notifications != null:
					_notifications.last_banner_stage = stage_num
				show_stage_banner(stage_num, stage_upper, disp_tot_cores)
		elif phase == VoxelTypes.GamePhase.STAGE_CLEAR \
				or phase == VoxelTypes.GamePhase.GAME_OVER \
				or phase == VoxelTypes.GamePhase.VICTORY:
			if _notifications != null:
				_notifications.hide_stage_banner(false)
		if not focus_blocked:
			focus_active_button(phase)
	elif stage_changed and is_live_play:
		if _notifications != null:
			_notifications.last_banner_stage = stage_num
		show_stage_banner(stage_num, stage_upper, disp_tot_cores)

	if phase == VoxelTypes.GamePhase.STAGE_CLEAR \
			or phase == VoxelTypes.GamePhase.GAME_OVER \
			or phase == VoxelTypes.GamePhase.VICTORY:
		if phase != _last_end_phase or sim.score != _last_end_score or stage_num != _last_end_stage:
			_last_end_phase = phase
			_last_end_score = sim.score
			_last_end_stage = stage_num
			if phase == VoxelTypes.GamePhase.STAGE_CLEAR:
				_clear_subtitle.text = "%s DEMOLISHED!" % stage_upper
				_clear_stats.text = "SCRAP: %s   ·   CORE SHARDS: %d   ·   MAX COMBO: x%d" % [
					BigNumScript.fmt(scrap_val_num), shards_num, sim.max_combo
				]
			elif phase == VoxelTypes.GamePhase.VICTORY:
				_end_title.text = "VICTORY!"
				_end_title.add_theme_color_override("font_color", COL_GOLD)
				_end_card.add_theme_stylebox_override("panel", _sb_end_gold)
				_end_subtitle.text = "VOXEL EMPIRE DEMOLISHED!"
				_end_subtitle.add_theme_color_override("font_color", COL_CYAN)
				_end_stats.text = "TOTAL SCRAP: %s   ·   MAX COMBO: x%d" % [
					BigNumScript.fmt(scrap_val_num), sim.max_combo
				]
			else:
				_end_title.text = "RUN COMPLETE"
				_end_title.add_theme_color_override("font_color", COL_RED)
				_end_card.add_theme_stylebox_override("panel", _sb_end_red)
				_end_subtitle.text = "REACHED STAGE %d — %s" % [stage_num, stage_upper]
				_end_stats.text = "SCRAP: %s   ·   MAX COMBO: x%d" % [
					BigNumScript.fmt(scrap_val_num), sim.max_combo
				]


func _build_cues() -> void:
	# Sweet-Spot Imminent Cue
	var cue_wrap := _make_center_band(0.84, 0.94)
	_sweet_cue = PanelContainer.new()
	_sweet_cue.add_theme_stylebox_override("panel", _make_style(Color(0.24, 0.16, 0.02, 0.94), COL_GOLD, 16, 2, 20, 6, 5))
	_sweet_cue.visible = false
	_sweet_cue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cue_wrap.add_child(_sweet_cue)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 8)
	sh.alignment = BoxContainer.ALIGNMENT_CENTER
	_sweet_cue.add_child(sh)
	sh.add_child(_make_icon("charge_swing", 22))
	sh.add_child(_make_label("SWING NOW!", 20, COL_GOLD))
	sh.add_child(_make_icon("charge_swing", 22))

	# Serve Prompt
	var serve_wrap := _make_center_band(0.74, 0.92)
	_serve_prompt = PanelContainer.new()
	_serve_prompt.add_theme_stylebox_override("panel", _make_style(Color(0.03, 0.06, 0.12, 0.82), COL_BORDER, 10, 1, 18, 9, 2))
	_serve_prompt.visible = false
	_serve_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	serve_wrap.add_child(_serve_prompt)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 4)
	_serve_prompt.add_child(sv)
	_serve_label = _make_label("LMB / RT   ·   Serve", 17, COL_TEXT)
	_serve_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sv.add_child(_serve_label)
	var hint := _make_label("Move with WASD   ·   Aim with mouse   ·   Hold to charge", 13, COL_MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sv.add_child(hint)


func _build_daily_and_photo_bars() -> void:
	# F2 Daily Challenge Active Status Pill (top-center below stage pill)
	_daily_wrap = _make_center_band(0.11, 0.17)
	_daily_wrap.visible = false
	var d_panel := PanelContainer.new()
	d_panel.add_theme_stylebox_override("panel", _make_style(Color(0.18, 0.11, 0.03, 0.94), COL_GOLD, 10, 2, 14, 5, 4))
	_daily_wrap.add_child(d_panel)
	var dh := HBoxContainer.new()
	dh.add_theme_constant_override("separation", 10)
	d_panel.add_child(dh)
	_daily_lbl = _make_label("DAILY · FIXED LOADOUT", 13, COL_GOLD)
	dh.add_child(_daily_lbl)
	var exit_btn := _make_button("EXIT DAILY", COL_RED, Vector2(96, 26), 11)
	exit_btn.focus_mode = Control.FOCUS_NONE
	exit_btn.pressed.connect(func() -> void: exit_daily_requested.emit())
	dh.add_child(exit_btn)

	# F3 Minimal Photo Mode Bottom Bar
	_photo_wrap = _make_center_band(0.90, 0.98)
	_photo_wrap.visible = false
	var p_panel := PanelContainer.new()
	p_panel.add_theme_stylebox_override("panel", _make_style(Color(0.03, 0.05, 0.10, 0.88), COL_CYAN, 10, 1, 16, 6, 4))
	_photo_wrap.add_child(p_panel)
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 10)
	p_panel.add_child(ph)
	_photo_lbl = _make_label("PHOTO MODE  ·  WASD/QE Fly · Shift Fast · F12/Space Save PNG · P/Esc Exit", 12, COL_CYAN)
	ph.add_child(_photo_lbl)
	var snap_btn := _make_button("SAVE PNG", COL_GOLD, Vector2(88, 26), 11)
	snap_btn.focus_mode = Control.FOCUS_NONE
	snap_btn.pressed.connect(func() -> void: photo_screenshot_requested.emit())
	ph.add_child(snap_btn)
	var pexit_btn := _make_button("EXIT [P]", COL_BORDER, Vector2(76, 26), 11)
	pexit_btn.focus_mode = Control.FOCUS_NONE
	pexit_btn.pressed.connect(func() -> void: photo_exit_requested.emit())
	ph.add_child(pexit_btn)


func _build_boss_and_modifier_bars() -> void:
	# Milestone 6: Top-center Boss Health & Phase Bar (clear of Top Bar, Crosshair, ContractCard, ShopDrawer)
	_boss_wrap = _make_center_band(0.11, 0.23)
	_boss_wrap.visible = false
	var bp := PanelContainer.new()
	bp.custom_minimum_size = Vector2(476, 0)
	bp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bp.add_theme_stylebox_override("panel", _make_style(Color(0.12, 0.03, 0.05, 0.94), COL_RED, 10, 2, 16, 8, 6))
	_boss_wrap.add_child(bp)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 4)
	bp.add_child(bv)
	var b_top := HBoxContainer.new()
	b_top.add_theme_constant_override("separation", 8)
	bv.add_child(b_top)
	_boss_name_lbl = _make_label("BOSS · THE IRON CATHEDRAL", 14, COL_GOLD)
	_boss_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_top.add_child(_boss_name_lbl)
	_boss_comp_lbl = _make_label("SUPPORTS 4/4", 11, COL_CYAN)
	b_top.add_child(_boss_comp_lbl)
	_boss_phase_lbl = _make_label("PHASE 1/1 · 100%", 12, COL_TEXT)
	b_top.add_child(_boss_phase_lbl)
	var bar_bg := ColorRect.new()
	bar_bg.custom_minimum_size = Vector2(440, 10)
	bar_bg.color = Color(0.06, 0.03, 0.05, 0.94)
	bv.add_child(bar_bg)
	_boss_bar_fill = ColorRect.new()
	_boss_bar_fill.size = Vector2(440, 10)
	_boss_bar_fill.color = COL_RED
	bar_bg.add_child(_boss_bar_fill)
	var b_bot := HBoxContainer.new()
	b_bot.add_theme_constant_override("separation", 8)
	bv.add_child(b_bot)
	_boss_mech_lbl = _make_label("", 11, COL_MUTED)
	_boss_mech_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boss_mech_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b_bot.add_child(_boss_mech_lbl)
	_boss_weak_lbl = _make_label("★ WEAK POINT OPEN!", 12, COL_GOLD)
	_boss_weak_lbl.visible = false
	b_bot.add_child(_boss_weak_lbl)

	# Milestone 6: Compact Dynamic Stage Modifier Badge
	_mod_wrap = _make_center_band(0.11, 0.16)
	_mod_wrap.visible = false
	var mp := PanelContainer.new()
	mp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mp.add_theme_stylebox_override("panel", _make_style(Color(0.04, 0.06, 0.12, 0.90), COL_BORDER, 10, 1, 12, 4, 4))
	_mod_wrap.add_child(mp)
	var mh := HBoxContainer.new()
	mh.add_theme_constant_override("separation", 7)
	mp.add_child(mh)
	_mod_dot = ColorRect.new()
	_mod_dot.custom_minimum_size = Vector2(10, 10)
	_mod_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_mod_dot.color = COL_GOLD
	mh.add_child(_mod_dot)
	_mod_lbl = _make_label("MODIFIER", 11, COL_GOLD)
	mh.add_child(_mod_lbl)


func _build_title_overlay() -> void:
	_title_overlay = ColorRect.new()
	_title_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title_overlay.color = Color(0.012, 0.032, 0.075, 0.38)
	add_child(_title_overlay)
	var center := CenterContainer.new()
	center.anchor_right = 0.55
	center.anchor_bottom = 1.0
	_title_overlay.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 494
	card.add_theme_stylebox_override("panel", Club.box(Club.NAVY, Club.LINE, 32, 26, 2))
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)
	var brand := HBoxContainer.new()
	brand.alignment = BoxContainer.ALIGNMENT_CENTER
	brand.add_theme_constant_override("separation", 12)
	v.add_child(brand)
	brand.add_child(_make_icon("ball_standard", 32))
	brand.add_child(Club.label("D E M O L I T I O N    C L U B", 15, Club.GOLD))
	brand.add_child(_make_icon("bat", 32))
	Club.seam(v)
	var title := Club.label("VOXEL SLUGGER", 47)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_constant_override("outline_size", 5)
	title.add_theme_color_override("font_outline_color", Color("285077"))
	v.add_child(title)
	var sub := Club.label("Swing for the cores. Build your crew.", 17, Club.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	_title_play_btn = Club.button("PLAY", Vector2(0, 56), 24, true)
	_title_play_btn.pressed.connect(func() -> void: play_requested.emit())
	v.add_child(_title_play_btn)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	var names := ["Settings", "Controls", "Projectiles", "Player stats"]
	var icons := ["tempo", "bat", "ball_fire", "core_shard"]
	for i: int in range(names.size()):
		var btn := Club.button(names[i], Vector2(200, 52), 17)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.icon = IconFactoryScript.get_icon(icons[i])
		btn.expand_icon = true
		btn.add_theme_constant_override("icon_max_width", 26)
		if i == 0:
			btn.pressed.connect(func() -> void: settings_requested.emit())
		else:
			btn.pressed.connect(guide_requested.emit.bind(i))
		grid.add_child(btn)
	_title_daily_btn = Club.button(Club.daily_button_label(), Vector2(0, 42), 15)
	_title_daily_btn.icon = IconFactoryScript.get_icon("ball_meteor")
	_title_daily_btn.expand_icon = true
	_title_daily_btn.add_theme_constant_override("icon_max_width", 22)
	_title_daily_btn.pressed.connect(func() -> void: daily_challenge_requested.emit())
	v.add_child(_title_daily_btn)
	Club.seam(v)
	var pill_center := CenterContainer.new()
	v.add_child(pill_center)
	var steam_pill := PanelContainer.new()
	steam_pill.add_theme_stylebox_override("panel", _make_style(Color(0.028, 0.045, 0.085, 0.92), COL_BORDER, 14, 1, 14, 5))
	pill_center.add_child(steam_pill)
	var pill_row := HBoxContainer.new()
	pill_row.add_theme_constant_override("separation", 8)
	pill_row.alignment = BoxContainer.ALIGNMENT_CENTER
	steam_pill.add_child(pill_row)
	_steam_status_dot = Panel.new()
	_steam_status_dot.custom_minimum_size = Vector2(10, 10)
	_steam_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill_row.add_child(_steam_status_dot)
	_steam_status_label = _make_label("OFFLINE MODE", 13, COL_MUTED)
	pill_row.add_child(_steam_status_label)


func _build_stage_clear_overlay() -> void:
	_stage_clear_overlay = ColorRect.new()
	_stage_clear_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage_clear_overlay.color = Color(0.02, 0.03, 0.07, 0.62)
	_stage_clear_overlay.visible = false
	add_child(_stage_clear_overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage_clear_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 0)
	card.add_theme_stylebox_override("panel", _make_style(COL_BG_MODAL, COL_GREEN, 14, 2, 36, 30, 12))
	center.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	card.add_child(v)
	var hdr := _make_label("STAGE CLEAR!", 44, COL_GREEN)
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hdr)
	_clear_subtitle = _make_label("FORTRESS DEMOLISHED!", 18, COL_TEXT)
	_clear_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_clear_subtitle)
	Club.seam(v)
	_clear_stats = _make_label("SCRAP: 0   ·   CORE SHARDS: 0", 17, COL_GOLD)
	_clear_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_clear_stats)
	var btn_wrap := CenterContainer.new()
	v.add_child(btn_wrap)
	_next_stage_btn = _make_button("NEXT STAGE", COL_GREEN, Vector2(240, 54), 22)
	_next_stage_btn.pressed.connect(func() -> void: next_stage_requested.emit())
	btn_wrap.add_child(_next_stage_btn)


func _build_end_overlay() -> void:
	_end_overlay = ColorRect.new()
	_end_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_overlay.color = Color(0.02, 0.03, 0.07, 0.72)
	_end_overlay.visible = false
	add_child(_end_overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_overlay.add_child(center)

	_end_card = PanelContainer.new()
	_end_card.custom_minimum_size = Vector2(580, 0)
	_end_card.add_theme_stylebox_override("panel", _sb_end_gold)
	center.add_child(_end_card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	_end_card.add_child(v)
	_end_title = _make_label("VICTORY!", 46, COL_GOLD)
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_end_title)
	_end_subtitle = _make_label("", 18, COL_CYAN)
	_end_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_end_subtitle)
	Club.seam(v)
	_end_stats = _make_label("", 18, COL_TEXT)
	_end_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_end_stats)
	var btn_wrap := CenterContainer.new()
	v.add_child(btn_wrap)
	_play_again_btn = _make_button("PLAY AGAIN", COL_CYAN, Vector2(240, 54), 22)
	_play_again_btn.pressed.connect(func() -> void: restart_requested.emit())
	btn_wrap.add_child(_play_again_btn)


func _make_center_band(top_a: float, bot_a: float) -> CenterContainer:
	var c := CenterContainer.new()
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = top_a
	c.anchor_bottom = bot_a
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c


static func format_currency_tooltip(ledger: CurrencyLedgerScript, cur_id: String) -> String:
	if ledger == null:
		return ""
	var info: Dictionary = ledger.get_tooltip_breakdown(cur_id)
	var lines := PackedStringArray()
	lines.append("%s: %s" % [str(info.get("display_name", cur_id)), BigNumScript.fmt(float(info.get("balance", 0.0)))])
	lines.append("Rate: %s  |  Peak: %s" % [
		BigNumScript.fmt_rate(float(info.get("rate", 0.0))),
		BigNumScript.fmt_rate(float(info.get("peak_rate", 0.0))),
	])
	var tot_m: float = float((info.get("multipliers", {}) as Dictionary).get("total", 1.0))
	if tot_m > 1.01:
		lines.append("Total Multiplier: %.2fx" % tot_m)
	var sources: Dictionary = info.get("sources", {})
	if not sources.is_empty():
		var src_parts := PackedStringArray()
		for k: Variant in sources.keys():
			if src_parts.size() >= 3:
				break
			src_parts.append("%s: %s" % [str(k), BigNumScript.fmt(float(sources[k]))])
		lines.append("Sources: " + ", ".join(src_parts))
	return "\n".join(lines)


static func make_icon(icon_id: String, sz: int) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = IconFactoryScript.get_icon(icon_id)
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(sz, sz)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


static func make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


static func make_style(bg: Color, border: Color, radius: int, border_w: int, pad_x: int, pad_y: int, shadow_sz: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if shadow_sz > 0:
		sb.shadow_size = shadow_sz
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.44)
		sb.shadow_offset = Vector2(0, 3)
	return sb


static func make_button(label_text: String, accent: Color, min_size: Vector2, font_size: int) -> Button:
	return Club.button(label_text, min_size, font_size, accent == COL_GREEN or label_text == "PLAY AGAIN")


func _make_icon(icon_id: String, sz: int) -> TextureRect:
	return make_icon(icon_id, sz)


func _make_label(text: String, font_size: int, color: Color) -> Label:
	return make_label(text, font_size, color)


func _make_style(bg: Color, border: Color, radius: int, border_w: int, pad_x: int, pad_y: int, shadow_sz: int = 0) -> StyleBoxFlat:
	return make_style(bg, border, radius, border_w, pad_x, pad_y, shadow_sz)


func _make_button(label_text: String, accent: Color, min_size: Vector2, font_size: int) -> Button:
	return make_button(label_text, accent, min_size, font_size)
