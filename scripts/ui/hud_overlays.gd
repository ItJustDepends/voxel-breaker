class_name HudOverlays
extends Control

const Club := preload("res://scripts/ui/clubhouse.gd")

## Manages all full-screen overlays, celebration banners, callouts, cues, and toasts
## for HudController: Title Screen hero card, Controls strip, Stage-Clear/End overlays,
## Stage Objective banner, Offline Welcome-Back banner, New Currency Unlocked banner,
## Achievement Toast, Center Callouts, Sweet-Spot cue, and Serve prompt.
## Zero per-frame StyleBox or Node allocations.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const CurrencyLedgerScript := preload("res://scripts/incremental/currency_ledger.gd")
const FloatingPopupsScript := preload("res://scripts/ui/floating_popups.gd")
const SteamBridgeScript := preload("res://scripts/steam/steam_bridge.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")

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

const ACHIEVEMENT_NAMES: Dictionary = {
	"ACH_FIRST_SWEET_SPOT": "First Sweet Spot!",
	"ACH_METEOR_STRIKE": "Meteor Strike!",
	"ACH_STAGE_CLEAR_1": "Viaduct Breaker",
	"ACH_CAMPAIGN_CLEAR": "Voxel Slugger Champion",
	"ACH_COMBO_25": "Unstoppable 25x Combo",
	"ACH_FIRST_REACTION": "Elemental Alchemist!",
	"ACH_TOWER_COLLAPSE": "Demolition Expert!",
	"ACH_FROST_TURRET": "Cold Shoulder!",
	"ACH_MULTIBALL": "Prism Overload!",
	"ACH_PARRY_FIREBALL": "Return To Sender!",
	"ACH_FIRST_HIRE": "Foreman's First Hire!",
	"ACH_TEN_BALLS": "10-Ball Storm!",
	"ACH_GOLDEN_METEOR": "Golden Pinata Jackpot!",
	"ACH_FIRST_ASCENSION": "Golden Blueprint Ascension!",
	"ACH_ORBITAL_STRIKE": "Orbital Wrecking Beam!",
	"ACH_MILLION_SCRAP": "Million-Scrap Mogul!",
	"ACH_BILLION_SCRAP": "Billion-Scrap Tycoon!",
	"ACH_UNLOCK_ESSENCE": "Elemental Awakening!",
	"ACH_UNLOCK_RELICS": "Obsidian Vault Opened!",
	"ACH_REFINERY_MASTER": "Master Transmuter!",
}

# Banners & Callouts
var _banner_wrap: CenterContainer
var _banner_panel: PanelContainer
var _banner_title: Label
var _banner_sub: Label
var _banner_timer: float = 0.0
var _banner_active: bool = false
var _last_banner_stage: int = -1

var _offline_wrap: CenterContainer
var _offline_panel: PanelContainer
var _offline_title: Label
var _offline_sub: Label
var _offline_timer: float = 0.0
var _offline_active: bool = false

var _unlock_wrap: CenterContainer
var _unlock_panel: PanelContainer
var _unlock_icon: TextureRect
var _unlock_title: Label
var _unlock_sub: Label
var _unlock_timer: float = 0.0
var _unlock_active: bool = false

var _summary_wrap: CenterContainer
var _summary_panel: PanelContainer
var _summary_title: Label
var _summary_sub: Label
var _summary_timer: float = 0.0
var _summary_active: bool = false
var _colorblind_mode: bool = false

var _callout_wrap: CenterContainer
var _callout_label: Label
var _callout_timer: float = 0.0
var _callout_duration: float = 0.9
var _callout_priority: int = 0
var _callout_active: bool = false

var _sweet_cue: PanelContainer
var _serve_prompt: PanelContainer
var _serve_label: Label
var _pulse_time: float = 0.0

# Full-screen Modals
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

var _toast_panel: PanelContainer
var _toast_title: Label
var _toast_sub: Label
var _toast_timer: float = 0.0
var _toast_active: bool = false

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
	_build_banners_and_cues()
	_build_daily_and_photo_bars()
	_build_boss_and_modifier_bars()
	_build_title_overlay()
	_build_stage_clear_overlay()
	_build_end_overlay()
	_build_achievement_toast()
	refresh_steam_status()


func _process(delta: float) -> void:
	_pulse_time += delta

	if _boss_weak_open and _boss_weak_lbl != null and _boss_weak_lbl.visible:
		var wp: float = 0.70 + 0.30 * sin(_pulse_time * 9.0)
		_boss_weak_lbl.modulate = Color(1.0, wp, 0.25, 1.0)

	if _banner_timer > 0.0:
		_banner_timer = maxf(0.0, _banner_timer - delta)
		if not _banner_active:
			_banner_wrap.visible = true
			_banner_active = true
		_banner_panel.modulate.a = 1.0 if _banner_timer > 0.55 else clampf(_banner_timer / 0.55, 0.0, 1.0)
	elif _banner_active:
		_banner_wrap.visible = false
		_banner_active = false

	if _offline_timer > 0.0:
		_offline_timer = maxf(0.0, _offline_timer - delta)
		if not _offline_active:
			_offline_wrap.visible = true
			_offline_active = true
		_offline_panel.modulate.a = 1.0 if _offline_timer > 0.7 else clampf(_offline_timer / 0.7, 0.0, 1.0)
	elif _offline_active:
		_offline_wrap.visible = false
		_offline_active = false

	if _unlock_timer > 0.0:
		_unlock_timer = maxf(0.0, _unlock_timer - delta)
		if not _unlock_active:
			_unlock_wrap.visible = true
			_unlock_active = true
		_unlock_panel.modulate.a = 1.0 if _unlock_timer > 0.65 else clampf(_unlock_timer / 0.65, 0.0, 1.0)
	elif _unlock_active:
		_unlock_wrap.visible = false
		_unlock_active = false

	if _summary_timer > 0.0:
		_summary_timer = maxf(0.0, _summary_timer - delta)
		if not _summary_active:
			_summary_wrap.visible = true
			_summary_active = true
		_summary_panel.modulate.a = 1.0 if _summary_timer > 0.55 else clampf(_summary_timer / 0.55, 0.0, 1.0)
	elif _summary_active:
		_summary_wrap.visible = false
		_summary_active = false

	if _callout_timer > 0.0:
		_callout_timer = maxf(0.0, _callout_timer - delta)
		var elapsed: float = _callout_duration - _callout_timer
		var s: float = 1.0
		if elapsed < 0.12:
			s = lerpf(0.65, 1.12, elapsed / 0.12)
		elif elapsed < 0.24:
			s = lerpf(1.12, 1.0, (elapsed - 0.12) / 0.12)
		_callout_label.pivot_offset = _callout_label.size * 0.5
		_callout_label.scale = Vector2(s, s)
		_callout_label.modulate.a = 1.0 if _callout_timer >= 0.25 else clampf(_callout_timer / 0.25, 0.0, 1.0)
		if not _callout_active:
			_callout_wrap.visible = true
			_callout_active = true
	elif _callout_active:
		_callout_wrap.visible = false
		_callout_priority = 0
		_callout_active = false

	if _serve_prompt != null and _serve_prompt.visible:
		_serve_label.modulate.a = 0.78 + 0.22 * sin(_pulse_time * 4.5)

	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if not _toast_active:
			_toast_panel.visible = true
			_toast_active = true
		_toast_panel.modulate.a = 1.0 if _toast_timer > 0.4 else clampf(_toast_timer / 0.4, 0.0, 1.0)
	elif _toast_active and _toast_panel != null:
		_toast_panel.visible = false
		_toast_active = false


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
	if _toast_panel == null:
		return
	_toast_title.text = "ACHIEVEMENT UNLOCKED"
	_toast_sub.text = str(ACHIEVEMENT_NAMES.get(achievement_id, achievement_id))
	_toast_timer = 3.2
	_toast_panel.visible = true
	_toast_panel.modulate.a = 1.0
	_toast_active = true


func set_colorblind_mode(enabled: bool) -> void:
	_colorblind_mode = enabled


func show_offline_banner(seconds: float, scrap_earned: float, breakdown: Dictionary = {}) -> void:
	if _offline_wrap == null or (scrap_earned <= 0.0 and int(breakdown.get("stages_cleared", 0)) <= 0):
		return
	var cap_h: float = float(breakdown.get("cap_hours", 0.0))
	var away_str: String = BigNumScript.fmt_duration(seconds)
	if cap_h > 0.0:
		_offline_title.text = "WELCOME BACK, FOREMAN! (AWAY %s · CAP %.0fh)" % [away_str, cap_h]
	else:
		_offline_title.text = "WELCOME BACK, FOREMAN!"
	var stages_c: int = int(breakdown.get("stages_cleared", 0))
	var vox_f: int = int(breakdown.get("voxels_flattened", 0))
	if stages_c > 0 or vox_f > 0:
		_offline_sub.text = "%d STAGES CLEARED · +%s SCRAP · %s VOXELS FLATTENED" % [
			stages_c,
			BigNumScript.fmt(scrap_earned),
			BigNumScript.fmt(float(vox_f)),
		]
	elif breakdown.has("crew_scrap") or breakdown.has("cannon_scrap") or breakdown.has("drone_scrap"):
		var crew_s: float = float(breakdown.get("crew_scrap", 0.0))
		var can_s: float = float(breakdown.get("cannon_scrap", 0.0))
		var drn_s: float = float(breakdown.get("drone_scrap", 0.0))
		_offline_sub.text = "TOTAL +%s SCRAP  ·  CREW +%s · CANNONS +%s · DRONES +%s" % [
			BigNumScript.fmt(scrap_earned),
			BigNumScript.fmt(crew_s),
			BigNumScript.fmt(can_s),
			BigNumScript.fmt(drn_s),
		]
	else:
		_offline_sub.text = "AWAY %s   ·   YOUR CREW EARNED +%s SCRAP!" % [
			away_str,
			BigNumScript.fmt(scrap_earned),
		]
	_offline_timer = 7.0
	_offline_panel.modulate.a = 1.0
	_offline_wrap.visible = true
	_offline_active = true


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


func show_stage_summary(ev: Dictionary) -> void:
	if _summary_wrap == null:
		return
	var clear_sec: float = float(ev.get("clear_sec", 0.0))
	var vox: int = int(ev.get("voxels_destroyed", 0))
	var max_col: int = int(ev.get("max_collapse", 0))
	var best_cmb: int = int(ev.get("best_combo", 0))
	var is_rec: bool = bool(ev.get("is_new_record", false))
	var c_bonus: float = float(ev.get("contract_bonus", 0.0))
	if clear_sec <= 0.0 and vox <= 0:
		return
	_summary_title.text = "★ NEW PERSONAL RECORD! · CLEARED IN %.1fs" % clear_sec if is_rec else "STAGE DEMOLITION SUMMARY · %.1fs" % clear_sec
	_summary_title.add_theme_color_override("font_color", COL_GOLD if is_rec else COL_CYAN)
	var parts := PackedStringArray()
	parts.append("%s VOXELS" % BigNumScript.fmt(float(vox)))
	if max_col > 0:
		parts.append("MAX COLLAPSE %d" % max_col)
	if best_cmb >= 2:
		parts.append("BEST COMBO x%d" % best_cmb)
	if c_bonus > 0.0:
		parts.append("CONTRACT +%s" % BigNumScript.fmt(c_bonus))
	_summary_sub.text = "   ·   ".join(parts)
	_summary_timer = 3.8
	_summary_panel.modulate.a = 1.0
	_summary_wrap.visible = true
	_summary_active = true


func show_currency_unlock_banner(display_name: String, icon_id: String, desc: String, accent: Color = COL_GOLD) -> void:
	if _unlock_wrap == null:
		return
	_unlock_icon.texture = IconFactoryScript.get_icon(icon_id)
	_unlock_title.text = "NEW CURRENCY UNLOCKED: %s!" % display_name.to_upper()
	_unlock_title.add_theme_color_override("font_color", accent)
	_unlock_sub.text = desc
	_unlock_timer = 5.2
	_unlock_panel.modulate.a = 1.0
	_unlock_wrap.visible = true
	_unlock_active = true


func show_stage_banner(stage_num: int, stage_title_upper: String, core_count: int) -> void:
	if _banner_wrap == null:
		return
	_banner_title.text = "STAGE %d: %s" % [stage_num, stage_title_upper]
	_banner_sub.text = "SHATTER ALL %d ARMORED CORES  ·  TAB / Y   WORKSHOP" % maxi(1, core_count)
	_banner_timer = 2.6
	_banner_panel.modulate.a = 1.0
	_banner_wrap.visible = true
	_banner_active = true


func trigger_callout(text: String, color: Color, priority: int = 1, duration: float = 0.95) -> void:
	if _callout_label == null:
		return
	if _callout_timer > 0.15 and priority < _callout_priority:
		return
	_callout_priority = priority
	_callout_duration = duration
	_callout_timer = duration
	_callout_label.text = text
	_callout_label.add_theme_color_override("font_color", color)
	_callout_label.pivot_offset = _callout_label.size * 0.5
	_callout_wrap.visible = true
	_callout_active = true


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
		_serve_prompt.visible = (phase == VoxelTypes.GamePhase.SERVE)
		_stage_clear_overlay.visible = (phase == VoxelTypes.GamePhase.STAGE_CLEAR)
		_end_overlay.visible = (phase == VoxelTypes.GamePhase.GAME_OVER or phase == VoxelTypes.GamePhase.VICTORY)
		_last_phase = phase
		if phase == VoxelTypes.GamePhase.TITLE:
			_last_banner_stage = -1
			_banner_timer = 0.0
			_banner_wrap.visible = false
			_banner_active = false
			refresh_steam_status()
		elif phase == VoxelTypes.GamePhase.SERVE or phase == VoxelTypes.GamePhase.EXPANDING:
			if prev_phase != VoxelTypes.GamePhase.PLAYING or stage_num != _last_banner_stage:
				_last_banner_stage = stage_num
				show_stage_banner(stage_num, stage_upper, disp_tot_cores)
		elif phase == VoxelTypes.GamePhase.STAGE_CLEAR \
				or phase == VoxelTypes.GamePhase.GAME_OVER \
				or phase == VoxelTypes.GamePhase.VICTORY:
			_banner_timer = 0.0
			_banner_wrap.visible = false
			_banner_active = false
		if not focus_blocked:
			focus_active_button(phase)
	elif stage_changed and is_live_play:
		_last_banner_stage = stage_num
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


func _build_banners_and_cues() -> void:
	# Stage Objective Banner
	_banner_wrap = _make_center_band(0.14, 0.28)
	_banner_wrap.visible = false
	_banner_panel = PanelContainer.new()
	_banner_panel.add_theme_stylebox_override("panel", _make_style(Color(0.045, 0.065, 0.13, 0.94), COL_GOLD, 14, 2, 34, 12, 8))
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_wrap.add_child(_banner_panel)

	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 3)
	_banner_panel.add_child(bv)
	_banner_title = _make_label("STAGE 1: TIMBER MILL & STONE COMPOUND", 25, COL_TEXT)
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_constant_override("outline_size", 4)
	_banner_title.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.10, 0.95))
	bv.add_child(_banner_title)
	_banner_sub = _make_label("SHATTER ALL ARMORED CORES · TAB / Y   WORKSHOP", 14, COL_GOLD)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(_banner_sub)

	# Offline Welcome-Back Banner
	_offline_wrap = _make_center_band(0.12, 0.24)
	_offline_wrap.visible = false
	_offline_panel = PanelContainer.new()
	_offline_panel.add_theme_stylebox_override("panel", _make_style(Color(0.07, 0.14, 0.08, 0.96), COL_GOLD, 14, 2, 28, 12, 8))
	_offline_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_offline_wrap.add_child(_offline_panel)

	var oh := HBoxContainer.new()
	oh.add_theme_constant_override("separation", 12)
	_offline_panel.add_child(oh)
	oh.add_child(_make_icon("upg_offline", 32))
	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 3)
	oh.add_child(ov)
	_offline_title = _make_label("WELCOME BACK, FOREMAN!", 22, COL_GOLD)
	ov.add_child(_offline_title)
	_offline_sub = _make_label("AWAY 1h 00m · YOUR CREW EARNED +0 SCRAP!", 15, COL_GREEN)
	ov.add_child(_offline_sub)

	# Currency Discovery Unlock Banner
	_unlock_wrap = _make_center_band(0.16, 0.28)
	_unlock_wrap.visible = false
	_unlock_panel = PanelContainer.new()
	_unlock_panel.add_theme_stylebox_override("panel", _make_style(Color(0.06, 0.08, 0.16, 0.96), COL_GOLD, 14, 2, 26, 12, 10))
	_unlock_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_unlock_wrap.add_child(_unlock_panel)

	var uh := HBoxContainer.new()
	uh.add_theme_constant_override("separation", 12)
	_unlock_panel.add_child(uh)
	_unlock_icon = _make_icon("essence", 36)
	uh.add_child(_unlock_icon)
	var uv := VBoxContainer.new()
	uv.add_theme_constant_override("separation", 3)
	uh.add_child(uv)
	_unlock_title = _make_label("NEW CURRENCY UNLOCKED!", 21, COL_GOLD)
	uv.add_child(_unlock_title)
	_unlock_sub = _make_label("Open the Demolition Workshop [Tab / Y] to explore!", 14, COL_TEXT)
	uv.add_child(_unlock_sub)

	# Post-Stage Destruction Summary Strip (lower-upper safe band, non-blocking)
	_summary_wrap = _make_center_band(0.76, 0.86)
	_summary_wrap.visible = false
	_summary_panel = PanelContainer.new()
	_summary_panel.add_theme_stylebox_override("panel", _make_style(Color(0.04, 0.07, 0.14, 0.94), COL_CYAN, 12, 2, 22, 8, 8))
	_summary_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary_wrap.add_child(_summary_panel)
	var sum_v := VBoxContainer.new()
	sum_v.add_theme_constant_override("separation", 2)
	_summary_panel.add_child(sum_v)
	_summary_title = _make_label("STAGE DEMOLITION SUMMARY", 16, COL_CYAN)
	_summary_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sum_v.add_child(_summary_title)
	_summary_sub = _make_label("0 VOXELS · MAX COLLAPSE 0", 12, COL_TEXT)
	_summary_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sum_v.add_child(_summary_sub)

	# Dynamic Center-Upper Callout
	_callout_wrap = _make_center_band(0.25, 0.41)
	_callout_wrap.visible = false
	_callout_label = _make_label("SWEET SPOT!", 44, COL_GOLD)
	_callout_label.add_theme_constant_override("outline_size", 8)
	_callout_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.08, 0.95))
	_callout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout_wrap.add_child(_callout_label)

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
	_serve_prompt.add_theme_stylebox_override("panel", _make_style(COL_BG_MODAL, COL_CYAN, 12, 2, 26, 12, 8))
	_serve_prompt.visible = false
	_serve_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	serve_wrap.add_child(_serve_prompt)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 4)
	_serve_prompt.add_child(sv)
	_serve_label = _make_label("WASD RUN · MOUSE AIM · LMB / RT TO SERVE", 21, COL_CYAN)
	_serve_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sv.add_child(_serve_label)
	var hint := _make_label("HOLD LMB: CHARGE CATACLYSM SWING  ·  TAB / Y: LIVE WORKSHOP", 13, COL_MUTED)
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


func _build_achievement_toast() -> void:
	var wrap := MarginContainer.new()
	wrap.anchor_left = 1.0
	wrap.anchor_right = 1.0
	wrap.anchor_top = 1.0
	wrap.anchor_bottom = 1.0
	wrap.offset_left = -360
	wrap.offset_top = -98
	wrap.offset_right = -18
	wrap.offset_bottom = -18
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wrap)

	_toast_panel = PanelContainer.new()
	_toast_panel.add_theme_stylebox_override("panel", _make_style(Color(0.06, 0.08, 0.14, 0.96), COL_GOLD, 10, 2, 14, 10, 6))
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(_toast_panel)

	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 10)
	_toast_panel.add_child(th)
	th.add_child(_make_icon("permit", 28))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	th.add_child(v)
	_toast_title = _make_label("ACHIEVEMENT UNLOCKED", 11, COL_GOLD)
	v.add_child(_toast_title)
	_toast_sub = _make_label("First Sweet Spot!", 16, COL_TEXT)
	v.add_child(_toast_sub)


func _make_center_band(top_a: float, bot_a: float) -> CenterContainer:
	var c := CenterContainer.new()
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = top_a
	c.anchor_bottom = bot_a
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c


func _make_ctrl_row(icon_id: String, text: String, col: Color) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	r.add_child(_make_icon(icon_id, 18))
	r.add_child(_make_label(text, 13, col))
	return r


func _handle_milestone_event_callout(ev: Dictionary, popups: FloatingPopupsScript) -> Color:
	var ev_type: String = str(ev.get("type", ""))
	match ev_type:
		"boss_intro":
			trigger_callout("BOSS: %s!" % str(ev.get("boss_name", "MEGASTRUCTURE")).to_upper(), COL_GOLD, 7, 2.8)
			return COL_GOLD
		"boss_component_broken":
			trigger_callout("%s DESTROYED!" % str(ev.get("component_name", "SUPPORT")).to_upper(), Color(1.0, 0.52, 0.16), 6, 1.8)
			return Color(1.0, 0.52, 0.16)
		"boss_phase_shift":
			trigger_callout("BOSS PHASE %d!" % int(ev.get("phase", 2)), COL_RED, 7, 2.2)
			return COL_RED
		"boss_defeated":
			var b_unlock: String = str(ev.get("unlock_desc", ""))
			trigger_callout("BOSS DEFEATED! %s" % b_unlock if not b_unlock.is_empty() else "BOSS DEFEATED!", COL_GOLD, 8, 3.2)
			return COL_GOLD
		"earthquake_tremor":
			trigger_callout("SEISMIC TREMOR!", Color(0.96, 0.56, 0.20), 4, 1.1)
			return Color(0.0, 0.0, 0.0, 0.0)
		"crit_demolition":
			trigger_callout("2.5x CRITICAL DEMOLITION!", COL_GOLD, 5, 1.1)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "2.5x CRIT!", COL_GOLD, 24, 1.1, 3)
			return COL_GOLD
		"equipment_dropped":
			var is_leg: bool = (str(ev.get("rarity", "rare")) == "legendary")
			var col: Color = COL_GOLD if is_leg else COL_CYAN
			trigger_callout("%s GEAR: %s!" % ["★ LEGENDARY" if is_leg else "RARE", str(ev.get("name", "ITEM")).to_upper()], col, 7, 2.8)
			return col
		"legendary_demo_order":
			trigger_callout("DEMOLITION ORDER BLAST!", Color(1.0, 0.48, 0.14), 5, 1.1)
			return Color(1.0, 0.48, 0.14)
		"legendary_thunderclap":
			trigger_callout("THUNDERCLAP CHAIN!", Color(0.84, 0.56, 1.0), 5, 1.0)
			return Color(0.84, 0.56, 1.0)
		"legendary_aftershock":
			trigger_callout("AFTERSHOCK SLAM!", COL_CYAN, 5, 1.0)
			return COL_CYAN
		"daily_challenge_complete":
			trigger_callout("DAILY COMPLETE! SCORE %d (%.1fs)" % [int(ev.get("score", 0)), float(ev.get("clear_sec", 0.0))], COL_GOLD, 6, 3.0)
			return COL_GOLD
	return Color(-1.0, 0.0, 0.0, 0.0)


func handle_event_callout(ev: Dictionary, rem_cores: int, plot_tier: int, popups: FloatingPopupsScript) -> Color:
	## Routes sim events to callouts, banners & floating popups.
	## Returns non-transparent hit-confirm Color if crosshair X should flash.
	var m_col: Color = _handle_milestone_event_callout(ev, popups)
	if m_col.r >= 0.0:
		return m_col
	var ev_type: String = str(ev.get("type", ""))
	match ev_type:
		"bat_hit":
			var grade: int = int(ev.get("grade", 0))
			var charge_val: float = float(ev.get("charge_ratio", 0.0))
			if charge_val >= 0.85:
				trigger_callout("CATACLYSM SLUG!", COL_GOLD, 5, 1.15)
			elif bool(ev.get("meteor", false)):
				trigger_callout("METEOR BALL!", Color(1.0, 0.48, 0.14, 1.0), 5, 1.15)
			elif grade == VoxelTypes.HitGrade.SWEET_SPOT:
				trigger_callout("SWEET SPOT!", COL_GOLD, 4, 1.0)
			elif grade == VoxelTypes.HitGrade.GOOD:
				trigger_callout("SOLID HIT!", COL_CYAN, 2, 0.7)
			elif grade == VoxelTypes.HitGrade.BUNT:
				trigger_callout("BUNT", Color(0.65, 0.9, 1.0), 1, 0.55)
		"brick_break":
			var kind: int = int(ev.get("kind", 0))
			var combo_val: int = int(ev.get("combo", 0))
			var scrap_add: float = float(ev.get("scrap_add", ev.get("score_add", 0.0)))
			if popups != null and scrap_add > 0.0 and ev.has("pos"):
				popups.spawn_scrap(ev["pos"], scrap_add, kind == VoxelTypes.BrickKind.CORE)
			if kind == VoxelTypes.BrickKind.CORE:
				trigger_callout("FINAL CORE SHATTERED!" if rem_cores <= 0 else "CORE SHATTERED! %d LEFT" % rem_cores, Color(1.0, 0.26, 0.72, 1.0), 5, 1.25)
				return Color(1.0, 0.26, 0.72, 1.0)
			elif combo_val >= 10 and (combo_val % 10 == 0):
				trigger_callout("COMBO x%d!" % combo_val, COL_CYAN if combo_val < 20 else COL_GOLD, 3, 0.85)
		"reaction":
			var rname: String = str(ev.get("reaction", ""))
			var rscrap: float = float(ev.get("scrap_add", ev.get("score_add", 400.0)))
			var rcol: Color = Color(0.32, 0.96, 0.36, 1.0) if (rname == "TOXIC_IGNITION" or rname == "ACID_ARC" or rname == "CRYO_BLIGHT") else (Color(0.42, 0.94, 1.0, 1.0) if rname == "THERMAL_SHOCK" else (Color(1.0, 0.36, 0.10, 1.0) if rname == "OVERLOAD" else Color(0.84, 0.56, 1.0, 1.0)))
			var rlbl: String = ("QUENCH SHATTER!" if bool(ev.get("quench", false)) else rname) + " +%s" % BigNumScript.fmt(rscrap)
			trigger_callout(rlbl, rcol, 5, 1.15)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "%s +%s!" % [rname, BigNumScript.fmt(rscrap)], rcol, 22, 1.2, 3)
			return rcol
		"collapse":
			var c_cnt: int = int(ev.get("count", ev.get("voxel_count", 0)))
			var c_scrap: float = float(ev.get("scrap_add", 0.0))
			if popups != null and ev.has("pos") and c_scrap > 0.0:
				popups.spawn_tagged(ev["pos"], "COLLAPSE +%s!" % BigNumScript.fmt(c_scrap), Color(1.0, 0.48, 0.14, 1.0), 24, 1.35, 2)
			if c_cnt >= 12:
				trigger_callout("COLLAPSE! +%s SCRAP" % BigNumScript.fmt(c_scrap) if c_scrap > 0.0 else "COLLAPSE! %d VOXELS" % c_cnt, COL_GOLD, 4, 1.1)
				return COL_GOLD
		"golden_pinata_spawn", "golden_pinata_spawned":
			trigger_callout("GOLDEN VOXEL PINATA! SMASH IT!", COL_GOLD, 6, 1.6)
		"golden_pinata_smashed":
			var f_lbl: String = str(ev.get("frenzy_label", "GOLDEN 7x FRENZY!"))
			trigger_callout(f_lbl, COL_GOLD, 6, 1.65)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], f_lbl, COL_GOLD, 28, 1.45, 4)
			return COL_GOLD
		"orbital_strike":
			var o_scrap: float = float(ev.get("scrap_add", 0.0))
			trigger_callout("ORBITAL WRECKING BEAM!", COL_CYAN, 5, 1.25)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "ORBITAL +%s!" % BigNumScript.fmt(o_scrap) if o_scrap > 0.0 else "ORBITAL STRIKE!", COL_CYAN, 26, 1.4, 5)
		"split_gate":
			var mult: int = int(ev.get("mult", 2))
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "SPLIT x%d!" % mult, Color(1.0, 0.26, 0.72, 1.0) if mult >= 5 else COL_CYAN, 20, 0.95, 3)
		"stage_expand":
			var spec := VoxelTypes.PlotTierSpec.for_tier(int(ev.get("plot_tier", plot_tier)))
			trigger_callout("PLOT EXPANDED: %s!" % spec.name.to_upper(), COL_GOLD, 6, 1.8)
		"ascension":
			trigger_callout("ASCENDED! +%d DEMOLITION PERMITS!" % int(ev.get("permits_gained", 1)), COL_GOLD, 6, 2.0)
		"currency_unlocked":
			show_currency_unlock_banner(
				str(ev.get("display_name", str(ev.get("currency", "CURRENCY")))),
				str(ev.get("icon_id", "scrap")),
				str(ev.get("desc", "Open Shop [TAB] to spend!")),
				ev.get("color", COL_GOLD)
			)
		"currency_gain":
			var cg_amt: float = float(ev.get("amount", 0.0))
			if popups != null and cg_amt > 0.0 and ev.has("pos"):
				popups.spawn_currency(ev["pos"], str(ev.get("currency", "scrap")), cg_amt)
		"refinery_transmute":
			trigger_callout("REFINERY TRANSMUTED!", COL_CYAN, 4, 1.0)
		"turret_frozen":
			trigger_callout("TURRET FROZEN!", Color(0.42, 0.94, 1.0, 1.0), 4, 0.95)
			return Color(0.42, 0.94, 1.0, 1.0)
		"vault_unlock":
			trigger_callout("VAULT UNLOCKED!", COL_GREEN, 5, 1.15)
			return COL_GREEN
		"prism_split":
			trigger_callout("MULTIBALL SPLIT!", COL_CYAN, 4, 1.0)
		"hazard_parried":
			trigger_callout("FIREBALL PARRIED!", COL_GOLD, 5, 1.1)
			return COL_GOLD
		"called_shot_hit":
			trigger_callout("CALLED SHOT!", COL_GOLD, 5, 1.15)
			return COL_GOLD
		"echo_clone_deployed":
			trigger_callout("ECHO CLONE DEPLOYED!", COL_CYAN, 3, 0.85)
		"combo_break":
			if int(ev.get("prev_combo", ev.get("lost_combo", 0))) >= 5:
				trigger_callout("COMBO BROKEN", COL_RED, 2, 0.70)
		"contract_progress", "contract_completed":
			if bool(ev.get("completed", false)) or ev_type == "contract_completed":
				trigger_callout("CONTRACT READY · CLEAR STAGE!", COL_CYAN, 5, 1.2)
		"orb_caught":
			var oe: int = int(ev.get("element", 0))
			var en: String = "FIRE" if oe == VoxelTypes.Element.FIRE else ("FROST" if oe == VoxelTypes.Element.FROST else ("LIGHTNING" if oe == VoxelTypes.Element.LIGHTNING else ("POISON" if oe == 4 else ("VOID" if oe == 5 else "NEUTRAL"))))
			var ec: Color = Color(1.0, 0.36, 0.10, 1.0) if oe == VoxelTypes.Element.FIRE else (Color(0.42, 0.94, 1.0, 1.0) if oe == VoxelTypes.Element.FROST else (Color(0.84, 0.56, 1.0, 1.0) if oe == VoxelTypes.Element.LIGHTNING else (Color(0.32, 0.96, 0.36, 1.0) if oe == 4 else COL_CYAN)))
			if _colorblind_mode and oe > 0:
				var cb: Dictionary = BalanceConfigScript.get_colorblind_glyph(oe)
				var g: String = str(cb.get("glyph", ""))
				if not g.is_empty():
					en = "%s %s" % [g, en]
			trigger_callout("BAT INFUSED: %s!" % en, ec, 3, 0.95)
		"tier_evolved":
			var new_t: int = int(ev.get("tier", 1))
			trigger_callout("★ TIER %d EVOLUTION UNLOCKED!" % (new_t + 1), COL_GOLD, 6, 1.55)
		"final_core_shatter":
			trigger_callout("FINAL CORE SHATTERED!", Color(1.0, 0.26, 0.72, 1.0), 6, 1.3)
			return Color(1.0, 0.26, 0.72, 1.0)
		"explosion":
			trigger_callout("CHAIN BLAST!", Color(1.0, 0.48, 0.14, 1.0), 3, 0.75)
		"stage_clear":
			show_stage_summary(ev)
			trigger_callout("★ NEW RECORD! FORTRESS DEMOLISHED!" if bool(ev.get("is_new_record", false)) else "FORTRESS DEMOLISHED!", COL_GOLD if bool(ev.get("is_new_record", false)) else COL_GREEN, 6, 1.35)
	return Color.TRANSPARENT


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
