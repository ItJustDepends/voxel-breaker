class_name HudNotifications
extends Control

## Transient HUD banners, callouts, and toasts extracted from HudOverlays:
## Stage Objective banner, Offline Welcome-Back banner, Currency Discovery Unlock banner,
## Post-Stage Destruction Summary strip, Center-Upper Callouts, and Achievement Toast.
## Zero per-frame StyleBox or Node allocations.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const FloatingPopupsScript := preload("res://scripts/ui/floating_popups.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const UpgradePreviewScript := preload("res://scripts/incremental/upgrade_preview.gd")
const DailySluggerScript := preload("res://scripts/incremental/daily_slugger_generator.gd")

signal offline_visibility_changed
signal inspect_ruins_requested
signal workshop_from_summary_requested
signal next_stage_from_summary_requested

const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_RED := Color(1.0, 0.28, 0.32, 1.0)
const COL_TEXT := Color(0.96, 0.97, 1.0, 1.0)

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

var _banner_wrap: CenterContainer
var _banner_panel: PanelContainer
var _banner_title: Label
var _banner_sub: Label
var _banner_timer: float = 0.0
var _banner_active: bool = false
var last_banner_stage: int = -1

var _offline_wrap: CenterContainer
var _offline_panel: PanelContainer
var _offline_dateline: Label
var _offline_title: Label
var _offline_sub: Label
var _offline_kicker: Label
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
var _last_announced_cores: int = -1

var _toast_panel: PanelContainer
var _toast_title: Label
var _toast_sub: Label
var _toast_timer: float = 0.0
var _toast_active: bool = false

var _clubhouse_wrap: CenterContainer
var _clubhouse_title: Label
var _clubhouse_stats: Label
var _clubhouse_active: bool = false

var _demo_wrap: CenterContainer
var _demo_title: Label
var _demo_sub: Label
var _demo_active: bool = false

var _intro_wrap: CenterContainer
var _intro_panel: PanelContainer
var _intro_title: Label
var _intro_sub: Label
var _intro_timer: float = 0.0
var _intro_active: bool = false

var _summary_btn_row: HBoxContainer
var _ruin_continue_wrap: MarginContainer
var _ruin_inspecting: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_banners()
	_build_callout_and_toast()
	_build_clubhouse_dps_bar()
	_build_demo_banner()
	_build_stage_intro_and_ruin_ui()


# The newspaper holds the stage introduction. Each lower priority message
# retains its own slot, so repeated hits never accumulate a playback backlog.
var cinematic_hud := false
var minimal_hud := false
var _docked := false
var _guide_visible := false
var _guide_lead := 0.0


func set_guide_visible(active: bool) -> void:
	if active == _guide_visible:
		return
	_guide_visible = active
	_guide_lead = 1.5 if active else 0.0
	sync_priority()



func set_docked(docked: bool) -> void:
	if docked == _docked:
		return
	_docked = docked
	for band in [_banner_wrap, _intro_wrap, _unlock_wrap, _callout_wrap, _summary_wrap]:
		band.offset_right = -432.0 if docked else 0.0
	var wrap := _toast_panel.get_parent() as Control
	wrap.offset_left = -792 if docked else -360
	wrap.offset_right = -450 if docked else -18
	wrap.offset_top = -140 if docked else -98
	wrap.offset_bottom = -60 if docked else -18


func stage_message_active() -> bool:
	return _offline_active or (not cinematic_hud and (_intro_active or _banner_active))


func sync_priority() -> void:
	var free := not _offline_active
	_summary_wrap.visible = free and _summary_active
	free = free and not _summary_active and not cinematic_hud
	_intro_wrap.visible = free and _intro_active
	_banner_wrap.visible = free and not _intro_active and _banner_active
	free = free and not (_intro_active or _banner_active)
	_unlock_wrap.visible = free and _unlock_active
	_callout_wrap.visible = free and not _unlock_active and _guide_lead <= 0.0 and _callout_active and (not minimal_hud or _callout_priority >= 5)
	_toast_panel.visible = free and not _unlock_active and _guide_lead <= 0.0 and not minimal_hud and _toast_active


func step_timers(delta: float) -> void:
	if _offline_active:
		_offline_timer = maxf(0.0, _offline_timer - delta)
		if _offline_timer <= 0.0:
			hide_offline_banner()
		else:
			_offline_panel.modulate.a = minf(1.0, _offline_timer / 0.7)
		sync_priority()
		return

	# Let a newly revealed message keep its full duration on the transition frame.
	if _summary_active:
		_summary_timer = maxf(0.0, _summary_timer - delta)
		_summary_active = _summary_timer > 0.0
		_summary_panel.modulate.a = minf(1.0, _summary_timer / 0.55)
	elif _intro_active:
		_intro_timer = maxf(0.0, _intro_timer - delta)
		_intro_active = _intro_timer > 0.0
		_intro_panel.modulate.a = minf(1.0, _intro_timer / 0.45)
	elif _banner_active:
		_banner_timer = maxf(0.0, _banner_timer - delta)
		_banner_active = _banner_timer > 0.0
		_banner_panel.modulate.a = minf(1.0, _banner_timer / 0.55)
	elif _unlock_active:
		_unlock_timer = maxf(0.0, _unlock_timer - delta)
		_unlock_active = _unlock_timer > 0.0
		_unlock_panel.modulate.a = minf(1.0, _unlock_timer / 0.65)
	elif _guide_lead > 0.0:
		_guide_lead = maxf(0.0, _guide_lead - delta)
	else:
		if _callout_active:
			_callout_timer = maxf(0.0, _callout_timer - delta)
			_callout_active = _callout_timer > 0.0
			if not _callout_active:
				_callout_priority = 0
			_callout_label.modulate.a = minf(1.0, _callout_timer / 0.25)
		if _toast_active:
			_toast_timer = maxf(0.0, _toast_timer - delta)
			_toast_active = _toast_timer > 0.0
			_toast_panel.modulate.a = minf(1.0, _toast_timer / 0.4)
	sync_priority()


func hide_stage_banner(reset_stage: bool = false) -> void:
	if reset_stage:
		last_banner_stage = -1
		_last_announced_cores = -1
	_banner_timer = 0.0
	if _banner_wrap != null:
		_banner_wrap.visible = false
	_banner_active = false


func show_achievement_toast(achievement_id: String) -> void:
	if _toast_panel == null:
		return
	_toast_title.text = "ACHIEVEMENT UNLOCKED"
	_toast_sub.text = str(ACHIEVEMENT_NAMES.get(achievement_id, achievement_id))
	_toast_timer = 3.2
	_toast_panel.visible = true
	_toast_panel.modulate.a = 1.0
	_toast_active = true
	sync_priority()


func set_colorblind_mode(enabled: bool) -> void:
	_colorblind_mode = enabled


func set_clubhouse_dps_bar(active: bool, snap: Dictionary = {}) -> void:
	if _clubhouse_wrap == null:
		return
	if _clubhouse_active != active:
		_clubhouse_active = active
		_clubhouse_wrap.visible = active
	if not active:
		return
	var d1: float = float(snap.get("dps_1s", 0.0))
	var d5: float = float(snap.get("dps_5s", 0.0))
	var pk: float = float(snap.get("peak_dps", 0.0))
	var lh: float = float(snap.get("last_hit_dmg", 0.0))
	var lv: int = int(snap.get("last_crater_voxels", 0))
	var hits: int = int(snap.get("total_hits", 0))
	_clubhouse_stats.text = "DPS 1s: %s  ·  DPS 5s: %s  ·  PEAK: %s  ·  LAST HIT: %s (%d VOX)  ·  HITS: %d" % [
		BigNumScript.fmt(d1),
		BigNumScript.fmt(d5),
		BigNumScript.fmt(pk),
		BigNumScript.fmt(lh),
		lv,
		hits,
	]


func show_demo_complete_banner(cta_text: String = "") -> void:
	if _demo_wrap == null:
		return
	_demo_title.text = tr("UI_DEMO_COMPLETE") if tr("UI_DEMO_COMPLETE") != "UI_DEMO_COMPLETE" else "NEXT FEST DEMO COMPLETE!"
	_demo_sub.text = cta_text if not cta_text.is_empty() else (tr("UI_DEMO_WISHLIST") if tr("UI_DEMO_WISHLIST") != "UI_DEMO_WISHLIST" else "Wishlist Voxel Slugger on Steam for all 50+ stages, 5 Bosses & Mastery Trials!")
	_demo_wrap.visible = true
	_demo_active = true


func hide_demo_complete_banner() -> void:
	if _demo_wrap != null:
		_demo_wrap.visible = false
	_demo_active = false


func show_offline_banner(seconds: float, scrap_earned: float, breakdown: Dictionary = {}, roster: Variant = null) -> void:
	if _offline_wrap == null or (scrap_earned <= 0.0 and int(breakdown.get("stages_cleared", 0)) <= 0):
		return
	var ed: Dictionary = DailySluggerScript.generate_edition(seconds, scrap_earned, breakdown, roster)
	if _offline_dateline != null:
		_offline_dateline.text = "%s  ·  %s" % [str(ed.get("masthead", "THE DAILY SLUGGER")), str(ed.get("dateline", "SPECIAL EDITION"))]
	_offline_title.text = str(ed.get("headline", "WELCOME BACK, FOREMAN!"))
	var bullets_raw: Variant = ed.get("bullets", [])
	var lines := PackedStringArray()
	if bullets_raw is Array:
		for b: Variant in (bullets_raw as Array):
			lines.append("• %s" % str(b))
	_offline_sub.text = "\n".join(lines) if not lines.is_empty() else ("AWAY %s · +%s SCRAP" % [BigNumScript.fmt_duration(seconds), BigNumScript.fmt(scrap_earned)])
	if _offline_kicker != null:
		_offline_kicker.text = "\"%s\"" % str(ed.get("kicker", "Management suspects excessive use of explosives."))
	_offline_timer = 12.0
	_offline_panel.modulate.a = 1.0
	_offline_wrap.visible = true
	_offline_active = true
	sync_priority()
	offline_visibility_changed.emit()


func is_offline_banner_active() -> bool:
	return _offline_active


func hide_offline_banner() -> void:
	if not _offline_active:
		return
	_offline_timer = 0.0
	_offline_active = false
	_offline_wrap.visible = false
	sync_priority()
	offline_visibility_changed.emit()


func show_stage_summary(ev: Dictionary) -> void:
	if _summary_wrap == null:
		return
	var clear_sec: float = float(ev.get("clear_sec", 0.0))
	var vox: int = int(ev.get("voxels_destroyed", 0))
	var max_col: int = int(ev.get("max_collapse", 0))
	var best_cmb: int = int(ev.get("best_combo", 0))
	var is_rec: bool = bool(ev.get("is_new_record", false))
	var c_bonus: float = float(ev.get("contract_bonus", 0.0))
	var max_spd: float = float(ev.get("max_ball_speed", 0.0))
	var best_imp: float = float(ev.get("best_impact_scrap", 0.0))
	var mvp: String = str(ev.get("mvp_worker", ""))
	var has_rep: bool = bool(ev.get("has_replay_highlight", false))
	if clear_sec <= 0.0 and vox <= 0:
		return
	_summary_title.text = "★ NEW PERSONAL RECORD! · CLEARED IN %.1fs" % clear_sec if is_rec else "STAGE DEMOLITION REPORT · %.1fs" % clear_sec
	_summary_title.add_theme_color_override("font_color", COL_GOLD if is_rec else COL_CYAN)
	var parts := PackedStringArray()
	parts.append("%s VOXELS" % BigNumScript.fmt(float(vox)))
	if max_col > 0:
		parts.append("MAX COLLAPSE %d" % max_col)
	if max_spd > 0.0:
		parts.append("FASTEST %.0f u/s" % max_spd)
	if best_imp > 0.0:
		parts.append("BEST HIT %s" % BigNumScript.fmt(best_imp))
	if not mvp.is_empty():
		parts.append("MVP %s" % mvp.to_upper())
	if best_cmb >= 2:
		parts.append("BEST x%d" % best_cmb)
	if c_bonus > 0.0:
		parts.append("CONTRACT +%s" % BigNumScript.fmt(c_bonus))
	if has_rep:
		parts.append("[F6] INSTANT REPLAY")
	_summary_sub.text = "  ·  ".join(parts)
	var manual_pause: bool = not bool(ev.get("auto_advance", true))
	if _summary_btn_row != null:
		_summary_btn_row.visible = manual_pause
	if _ruin_continue_wrap != null:
		_ruin_continue_wrap.visible = false
	_ruin_inspecting = false
	_summary_timer = 999.0 if manual_pause else 4.6
	_summary_panel.modulate.a = 1.0
	_summary_wrap.visible = true
	_summary_active = true
	sync_priority()


func show_stage_intro_banner(stage_name: String, stage_num: int, modifier_name: String = "", district_name: String = "", mechanic_hint: String = "") -> void:
	if _intro_wrap == null:
		return
	var s_up: String = stage_name.to_upper() if not stage_name.is_empty() else "ARENA"
	if not district_name.is_empty():
		_intro_title.text = "%s — %s" % [district_name.to_upper(), s_up]
	else:
		_intro_title.text = "STAGE %d  ·  %s" % [maxi(1, stage_num), s_up]
	var sub_parts := PackedStringArray()
	if not mechanic_hint.is_empty():
		sub_parts.append(mechanic_hint.to_upper())
	if not modifier_name.is_empty():
		sub_parts.append(modifier_name.to_upper())
	sub_parts.append("[SPACE / CLICK] SKIP")
	_intro_sub.text = "  ·  ".join(sub_parts)
	# The flyover already identifies this stage. Do not repeat the objective card.
	hide_stage_banner()
	_intro_timer = 2.6
	_intro_panel.modulate.a = 1.0
	_intro_wrap.visible = true
	_intro_active = true
	sync_priority()


func hide_stage_intro_banner() -> void:
	_intro_timer = 0.0
	if _intro_wrap != null:
		_intro_wrap.visible = false
	_intro_active = false


func is_intro_banner_active() -> bool:
	return _intro_active


func enter_ruin_inspection_mode() -> void:
	_ruin_inspecting = true
	_summary_timer = 0.0
	_summary_active = false
	if _summary_wrap != null:
		_summary_wrap.visible = false
	if _ruin_continue_wrap != null:
		_ruin_continue_wrap.visible = true
	inspect_ruins_requested.emit()


func hide_stage_summary() -> void:
	_ruin_inspecting = false
	_summary_timer = 0.0
	_summary_active = false
	if _summary_wrap != null:
		_summary_wrap.visible = false
	if _ruin_continue_wrap != null:
		_ruin_continue_wrap.visible = false


static func format_speed_pill(snap: Dictionary) -> Dictionary:
	var sel: float = float(snap.get("selected", snap.get("selected_speed", 1.0)))
	var eff: float = float(snap.get("effective", snap.get("effective_speed", 1.0)))
	var max_u: float = float(snap.get("max_unlocked", 1.0))
	var bat_slow: bool = bool(snap.get("manual_slowed", snap.get("manual_slowdown", sel > 1.01 and eff <= 1.01)))
	var txt: String = "SPD 1.0x (BAT)" if bat_slow else ("SPD %.1fx" % sel)
	var tip: String = "Game Speed (click to cycle)\n1.5x: 1st Ascension · 2.0x: Auto-Foreman / 10 Crew\n3.0x: 3rd Asc / 4 Prestige · 4.0x: 5th Asc + 25 Crew\nMax unlocked: %.1fx" % max_u
	return {"text": txt, "tooltip": tip, "highlight": (sel > 1.01 or bat_slow)}


static func sync_speed_btn(btn: Button, speed_ctrl: Variant, econ: Variant, cache: Dictionary) -> void:
	var snap: Dictionary = speed_ctrl.get_snapshot(econ)
	var sp: Dictionary = format_speed_pill(snap)
	cache["speed_up"] = sp["highlight"]
	cache["speed_unlocked"] = float(snap.get("max_unlocked", 1.0)) > 1.0
	var st: String = str(sp["text"])
	if st != str(cache.get("sp_t", "")):
		cache["sp_t"] = st
		btn.text = st
		btn.tooltip_text = str(sp["tooltip"])
		btn.add_theme_color_override("font_color", COL_GOLD if bool(sp["highlight"]) else COL_CYAN)


static func sync_play_mode_btn(btn: Button, is_mgr: bool, cache: Dictionary) -> void:
	var mk: int = 1 if is_mgr else 0
	if mk == int(cache.get("pm_m", -1)):
		return
	cache["pm_m"] = mk
	btn.text = "MANAGER [M]" if is_mgr else "SLUGGER [M]"
	btn.add_theme_color_override("font_color", COL_GOLD if is_mgr else COL_CYAN)
	btn.tooltip_text = "Switch between Slugger Mode (manual batting) and Manager Mode (diorama + free cursor + relaxed auto-batting) [M]"


static func apply_dugout_hud_layout(top_bar: Control, open: bool, is_mgr: bool, combat_nodes: Array, clone_panel: Control, clone_unlocked: bool) -> void:
	if top_bar != null:
		top_bar.offset_right = -432.0 if open else 0.0
	var hide_cbt: bool = open or is_mgr
	for n: Variant in combat_nodes:
		if n is Control:
			(n as Control).visible = not hide_cbt
	if clone_panel != null:
		clone_panel.visible = (not hide_cbt) and clone_unlocked


static func sync_demo_phase_pill(panel: PanelContainer, lbl: Label, sim: GameSim, cache: Dictionary) -> void:
	if sim == null or sim._ingestor == null or sim._ingestor.demo_phases == null:
		if panel.visible:
			panel.visible = false
		return
	var show_p: bool = sim.phase != VoxelTypes.GamePhase.TITLE
	if panel.visible != show_p:
		panel.visible = show_p
	if not show_p:
		return
	var snap: Dictionary = sim._ingestor.demo_phases.get_snapshot()
	var pid: int = int(snap.get("phase", 0))
	if pid != int(cache.get("dp_id", -1)):
		cache["dp_id"] = pid
		lbl.text = str(snap.get("name", "BREACH")).to_upper()
		var col: Color = snap.get("color", COL_CYAN) if snap.get("color", COL_CYAN) is Color else COL_CYAN
		lbl.add_theme_color_override("font_color", col)
		panel.tooltip_text = str(snap.get("hint", ""))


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
	sync_priority()


func show_stage_banner(stage_num: int, stage_title_upper: String, core_count: int) -> void:
	if _banner_wrap == null:
		return
	_last_announced_cores = maxi(1, core_count)
	if _intro_active:
		return
	_banner_title.text = "STAGE %d: %s" % [stage_num, stage_title_upper]
	_banner_sub.text = "DESTROY %d CORES" % maxi(1, core_count)
	_banner_timer = 2.6
	_banner_panel.modulate.a = 1.0
	_banner_wrap.visible = true
	_banner_active = true
	sync_priority()


func trigger_callout(text: String, color: Color, priority: int = 1, duration: float = 0.95) -> void:
	if _callout_label == null:
		return
	if _callout_timer > 0.15 and priority < _callout_priority:
		return
	_callout_priority = priority
	_callout_duration = duration
	_callout_timer = duration
	_callout_label.text = text
	_callout_label.modulate.a = 1.0
	_callout_label.add_theme_color_override("font_color", color)
	_callout_label.pivot_offset = _callout_label.size * 0.5
	_callout_wrap.visible = true
	_callout_active = true
	sync_priority()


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
		"corridor_gate_triggered":
			var gk: int = int(ev.get("kind", 0))
			var gtxt := "2x DAMAGE HOOP!"
			var gcol := COL_GOLD
			if gk == VoxelTypes.CorridorGateKind.HOOP_DAMAGE_4X:
				gtxt = "4x MEGA HOOP!"
				gcol = Color(1.0, 0.28, 0.78, 1.0)
			elif gk == VoxelTypes.CorridorGateKind.GATE_SPEED_BOOST:
				gtxt = "SPEED BOOST GATE!"
				gcol = COL_CYAN
			elif gk == VoxelTypes.CorridorGateKind.GATE_CHRONO_BRAKE:
				gtxt = "CHRONO BRAKE!"
				gcol = Color(0.45, 0.78, 1.0, 1.0)
			elif gk == VoxelTypes.CorridorGateKind.RING_ELEM_INFUSE:
				gtxt = "ELEMENTAL RING INFUSE!"
				gcol = Color(0.84, 0.56, 1.0, 1.0)
			trigger_callout(gtxt, gcol, 4, 0.95)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], gtxt, gcol, 22, 0.95, 3)
			return gcol
		"parachute_crate_collected":
			var ck: int = int(ev.get("kind", 0))
			var ctxt := "SUPPLY CRATE!"
			var ccol := COL_GOLD
			if ck == VoxelTypes.ParachuteCrateKind.CRATE_SCRAP_BURST:
				ctxt = "SUPPLY CRATE: +%s SCRAP!" % BigNumScript.fmt(float(ev.get("scrap_add", 0.0)))
			elif ck == VoxelTypes.ParachuteCrateKind.CRATE_ELEM_REFILL:
				ctxt = "SUPPLY CRATE: ELEMENTAL REFILL!"
				ccol = COL_CYAN
			elif ck == VoxelTypes.ParachuteCrateKind.CRATE_SUPER_REACH:
				ctxt = "SUPPLY CRATE: SUPER REACH!"
				ccol = COL_GREEN
			trigger_callout(ctxt, ccol, 5, 1.25)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], ctxt, ccol, 22, 1.15, 3)
			return ccol
		"speed_armor_deflect":
			trigger_callout("SPEED ARMOR DEFLECT! CHARGE SWING!", Color(1.0, 0.44, 0.18, 1.0), 3, 0.85)
			return Color(1.0, 0.44, 0.18, 1.0)
		"resonance_shatter":
			var r_cnt: int = maxi(1, int(ev.get("destroyed_count", 1)))
			trigger_callout("HARMONIC RESONANCE SHATTER! (%d)" % r_cnt, COL_CYAN, 5, 1.15)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "RESONANCE x%d!" % r_cnt, COL_CYAN, 24, 1.15, 3)
			return COL_CYAN
		"character_unlocked":
			trigger_callout("★ CHARACTER UNLOCKED: %s!" % str(ev.get("character_id", "")).to_upper(), COL_GOLD, 7, 2.5)
			return COL_GOLD
		"rocket_tank_launch":
			trigger_callout("ROCKET TANK IGNITED!", Color(1.0, 0.38, 0.14, 1.0), 4, 1.0)
			return Color(1.0, 0.38, 0.14, 1.0)
		"rocket_tank_detonate":
			trigger_callout("ROCKET TANK DETONATION!", Color(1.0, 0.48, 0.14, 1.0), 5, 1.15)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "FUEL BLAST!", Color(1.0, 0.42, 0.12, 1.0), 24, 1.15, 3)
			return Color(1.0, 0.48, 0.14, 1.0)
		"crane_cable_snap":
			trigger_callout("CRANE CABLE SNAPPED!", COL_GOLD, 5, 1.1)
			return COL_GOLD
		"crane_pendulum_smash":
			trigger_callout("WRECKING CRANE SMASH!", Color(1.0, 0.62, 0.16, 1.0), 5, 1.1)
			return Color(1.0, 0.62, 0.16, 1.0)
		"conduit_surge":
			var nodes: int = maxi(1, int(ev.get("cell_count", ev.get("count", 1))))
			trigger_callout("COPPER CONDUIT SURGE! (%d)" % nodes, COL_CYAN, 5, 1.15)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "SURGE x%d!" % nodes, COL_CYAN, 22, 1.1, 3)
			return COL_CYAN
		"collapse_crush":
			var crushed: int = maxi(1, int(ev.get("destroyed_count", ev.get("count", 1))))
			trigger_callout("CRUSHING COLLAPSE! (%d VOXELS)" % crushed, Color(1.0, 0.56, 0.16, 1.0), 5, 1.2)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "CRUSHED x%d!" % crushed, Color(1.0, 0.56, 0.16, 1.0), 24, 1.2, 3)
			return Color(1.0, 0.56, 0.16, 1.0)
		"void_devourer_echo":
			trigger_callout("VOID DEVOURER ECHO WELLS!", Color(0.76, 0.44, 1.0, 1.0), 5, 1.25)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "DEVOURER ECHO!", Color(0.84, 0.52, 1.0, 1.0), 24, 1.2, 3)
			return Color(0.76, 0.44, 1.0, 1.0)
		"mastery_trial_complete":
			var perk_t: String = str(ev.get("perk_desc", ev.get("trial_name", "PERK UNLOCKED")))
			trigger_callout("★ TRIAL MASTERED: %s!" % perk_t.to_upper(), COL_GOLD, 8, 3.2)
			return COL_GOLD
		"mastery_trial_failed":
			trigger_callout("TRIAL FAILED: %s" % str(ev.get("reason", "TIME EXPIRED")).to_upper(), COL_RED, 7, 2.4)
			return COL_RED
		"finisher_armed":
			trigger_callout("STRUCTURAL FAILURE! ONE FINAL HIT!", Color(1.0, 0.42, 0.76, 1.0), 6, 1.5)
			return Color(1.0, 0.42, 0.76, 1.0)
		"demolition_finisher_triggered":
			var f_scrap: float = float(ev.get("bonus_scrap", 0.0))
			var f_txt: String = "DEMOLITION FINISHER! +%s SCRAP" % BigNumScript.fmt(f_scrap) if f_scrap > 0.0 else "DEMOLITION FINISHER!"
			trigger_callout(f_txt, COL_GOLD, 7, 1.8)
			return COL_GOLD
	return Color(-1.0, 0.0, 0.0, 0.0)


static func frenzy_name(t: int) -> String:
	return ["7x DEMOLITION FRENZY", "+15 BALL STORM", "CRATER JACKPOT", "50x SLUGGER FEVER"][t] if t >= 0 and t <= 3 else "GOLDEN FRENZY"


static func build_pinned_tracker(parent: Control) -> Dictionary:
	var wrap := PanelContainer.new()
	wrap.name = "PinnedUpgradesWrap"
	wrap.anchor_left = 0.0
	wrap.anchor_right = 0.0
	wrap.offset_left = 14
	wrap.offset_top = 114
	wrap.offset_right = 268
	wrap.offset_bottom = 204
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.visible = false
	wrap.add_theme_stylebox_override("panel", _make_style(Color(0.042, 0.056, 0.105, 0.90), COL_GOLD, 9, 1, 9, 6, 3))
	parent.add_child(wrap)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(v)
	var rows: Array[Dictionary] = []
	for _i: int in range(2):
		var rv := VBoxContainer.new()
		rv.add_theme_constant_override("separation", 2)
		rv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rv.visible = false
		v.add_child(rv)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 6)
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rv.add_child(top)
		var nl := Label.new()
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.add_theme_font_size_override("font_size", 10)
		nl.add_theme_color_override("font_color", COL_TEXT)
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(nl)
		var el := Label.new()
		el.add_theme_font_size_override("font_size", 10)
		el.add_theme_color_override("font_color", COL_GOLD)
		el.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(el)
		var bg := ColorRect.new()
		bg.custom_minimum_size = Vector2(236, 4)
		bg.color = Color(0.12, 0.16, 0.24, 0.92)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rv.add_child(bg)
		var fill := ColorRect.new()
		fill.size = Vector2(0, 4)
		fill.color = COL_CYAN
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(fill)
		rows.append({"box": rv, "name": nl, "eta": el, "fill": fill})
	return {"wrap": wrap, "rows": rows}


static func sync_pinned_tracker(refs: Dictionary, econ: Variant, show_allowed: bool) -> void:
	if refs.is_empty():
		return
	var wrap: Control = refs["wrap"]
	if not show_allowed or econ == null:
		if wrap.visible:
			wrap.visible = false
		return
	var pinned: Array[String] = econ.get_pinned_upgrades()
	if pinned.is_empty():
		if wrap.visible:
			wrap.visible = false
		return
	wrap.visible = true
	var rows: Array = refs["rows"]
	var scrap_now: float = float(econ.scrap)
	for i: int in range(rows.size()):
		var row: Dictionary = rows[i]
		var box: Control = row["box"]
		if i < pinned.size():
			var uid: String = pinned[i]
			var pv: Dictionary = UpgradePreviewScript.compute_upgrade_preview(econ, uid, 1)
			var cost: float = maxf(1.0, float(pv.get("cost", 1.0)))
			var can_aff: bool = bool(pv.get("can_afford", scrap_now >= cost))
			var pct: float = 1.0 if can_aff else clampf(scrap_now / cost, 0.0, 1.0)
			var eta_s: String = UpgradePreviewScript.format_eta_short(float(pv.get("eta_sec", -1.0)), can_aff)
			box.visible = true
			(row["name"] as Label).text = "%s (%d%%)" % [str(pv.get("name", uid)).to_upper(), int(roundf(pct * 100.0))]
			var elbl: Label = row["eta"]
			elbl.text = eta_s
			elbl.add_theme_color_override("font_color", COL_GREEN if can_aff else COL_GOLD)
			var fill: ColorRect = row["fill"]
			fill.size.x = 236.0 * pct
			fill.color = COL_GREEN if can_aff else COL_CYAN
		else:
			box.visible = false


static func build_hud_styles() -> Dictionary:
	var tex := {}
	for k: String in ["core_pip_on", "core_pip_off", "ball_standard", "ball_fire", "ball_frost", "ball_lightning", "poison", "void", "ball_meteor", "ball_multi", "bat"]:
		tex[k] = IconFactoryScript.get_icon(k)
	var sb := {}
	var tr := Color.TRANSPARENT
	var c_bg := Color(0.042, 0.056, 0.105, 0.90)
	var c_bd := Color(0.24, 0.44, 0.68, 0.76)
	var c_org := Color(1.0, 0.48, 0.14)
	var c_fir := Color(1.0, 0.36, 0.10)
	var c_frs := Color(0.42, 0.94, 1.0)
	var c_ltn := Color(0.84, 0.56, 1.0)
	var c_psn := Color(0.32, 0.96, 0.36)
	var c_vd := Color(0.72, 0.46, 1.0)
	for p: Array in [
		["pip_0", Color(0.2, 0.25, 0.35, 0.72)], ["pip_g", COL_GOLD], ["pip_o", c_org],
		["ep_f", c_fir], ["ep_i", c_frs], ["ep_l", c_ltn], ["ep_p", c_psn], ["ep_v", c_vd],
	]:
		sb[p[0]] = _make_style(p[1], tr, 3, 0, 0, 0)
	for e: Array in [
		["wep_n", c_bg, c_bd, 9, 2, 10, 5, 3], ["wep_m", Color(0.22, 0.09, 0.04, 0.94), c_org, 9, 2, 10, 5, 4],
		["el_0", c_bg, c_bd, 9, 2, 9, 5, 3], ["el_f", Color(0.22, 0.07, 0.03, 0.94), c_fir, 9, 2, 9, 5, 4],
		["el_i", Color(0.04, 0.16, 0.24, 0.94), c_frs, 9, 2, 9, 5, 4], ["el_l", Color(0.15, 0.06, 0.26, 0.94), c_ltn, 9, 2, 9, 5, 4],
		["el_p", Color(0.04, 0.2, 0.08, 0.94), c_psn, 9, 2, 9, 5, 4], ["el_v", Color(0.10, 0.04, 0.22, 0.94), c_vd, 9, 2, 9, 5, 4],
		["dsh_1", Color(0.05, 0.17, 0.25, 0.92), COL_CYAN, 8, 2, 9, 4, 2], ["dsh_0", Color(0.06, 0.08, 0.14, 0.8), Color(0.25, 0.32, 0.45, 0.55), 8, 1, 9, 4, 0],
		["tmp_a", Color(0.2, 0.1, 0.04, 0.9), COL_GOLD, 8, 1, 9, 4, 2], ["tmp_b", Color(0.04, 0.15, 0.16, 0.9), COL_GREEN, 8, 1, 9, 4, 2], ["tmp_c", Color(0.08, 0.09, 0.22, 0.9), c_ltn, 8, 1, 9, 4, 2],
		["sh_1", Color(0.06, 0.3, 0.17, 0.98), COL_GREEN, 9, 2, 10, 5, 4], ["sh_1h", Color(0.11, 0.44, 0.24, 1.0), Color.WHITE, 9, 2, 10, 5, 5],
		["sh_0", Color(0.06, 0.1, 0.19, 0.94), COL_CYAN, 9, 2, 10, 5, 3], ["sh_0h", Color(0.1, 0.2, 0.34, 0.98), Color.WHITE, 9, 2, 10, 5, 4],
		["frnz", Color(0.24, 0.16, 0.02, 0.94), COL_GOLD, 10, 2, 14, 5, 5],
	]:
		sb[e[0]] = _make_style(e[1], e[2], e[3], e[4], e[5], e[6], e[7])
	return {"tex": tex, "sb": sb}


static func format_combo_badge(combo: int, tier: int, grace: bool) -> Dictionary:
	if grace and tier <= 0:
		return {"visible": true, "text": ("x%d · GRACE" % combo) if combo >= 2 else "GRACE · +10% SCR", "color": COL_GOLD}
	if combo < 2:
		return {"visible": false, "text": "", "color": COL_CYAN}
	var eff_t: int = maxi(tier, 5 if combo >= 250 else (4 if combo >= 100 else (3 if combo >= 50 else (2 if combo >= 25 else (1 if combo >= 5 else 0)))))
	var tag: String = ["", " · +10% SCR", " · +25% SPD", " · EXPLOSIVE", " · FRENZY", " · CATACLYSM"][clampi(eff_t, 0, 5)]
	var col: Color = Color(1.0, 0.26, 0.72) if eff_t >= 5 else (Color(1.0, 0.48, 0.14) if eff_t >= 3 else (COL_GOLD if eff_t >= 1 else COL_CYAN))
	return {"visible": true, "text": "x%d%s" % [combo, tag], "color": col}


func _handle_spectacle_event_callout(ev: Dictionary, popups: FloatingPopupsScript) -> Color:
	match str(ev.get("type", "")):
		"combo_tier_reached":
			var thr: int = int(ev.get("threshold", 5))
			var lbl: String = str(ev.get("label", ""))
			var txt: String = "%dx COMBO · %s!" % [thr, lbl.to_upper()] if not lbl.is_empty() else "%dx COMBO TIER!" % thr
			var col: Color = Color(1.0, 0.42, 0.76, 1.0) if thr >= 250 else (Color(1.0, 0.56, 0.16, 1.0) if thr >= 100 else COL_GOLD)
			trigger_callout(txt, col, 6 if thr >= 100 else 5, 1.35 if thr >= 100 else 1.1)
			return col
		"stadium_demolition_event":
			trigger_callout("250x GRAND SLAM CATACLYSM!", Color(1.0, 0.42, 0.76, 1.0), 8, 2.2)
			return Color(1.0, 0.42, 0.76, 1.0)
		"golden_opportunity_spawned":
			trigger_callout("GOLDEN TARGET: %s!" % str(ev.get("name", "GOLDEN TARGET")).to_upper(), COL_GOLD, 5, 1.4)
			return COL_GOLD
		"golden_opportunity_claimed":
			var detail: String = str(ev.get("detail", ""))
			var g_scrap: float = float(ev.get("scrap_bonus", 0.0))
			var g_name: String = str(ev.get("name", "GOLDEN")).to_upper()
			var ptxt: String = detail if not detail.is_empty() else ("%s +%s!" % [g_name, BigNumScript.fmt(g_scrap)] if g_scrap > 0.0 else "%s CLAIMED!" % g_name)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], ptxt, COL_GOLD, 24, 1.3, 4)
			return COL_GOLD
		"last_core_highlighted":
			trigger_callout("FINAL CORE MARKED!", COL_CYAN, 5, 1.8)
			return COL_CYAN
		"last_core_homing_active":
			trigger_callout("MAGNET LOCK ENGAGED!", COL_GOLD, 6, 2.0)
			return COL_GOLD
		"loaner_crew_deployed":
			trigger_callout("TRIAL CREW DEPLOYED! LOANER PITCHER ASSISTING", COL_GOLD, 6, 2.4)
			return COL_GOLD
		"loaner_crew_expired":
			trigger_callout("TRIAL CREW DONE — HIRE CREW [TAB]", COL_CYAN, 4, 2.0)
			return COL_CYAN
		"projectile_synergy":
			return _handle_synergy_callout(ev, popups)
		"demolition_phase_changed":
			var dp: int = int(ev.get("phase", 0))
			if dp >= 1 and dp <= 3:
				var pn: String = str(ev.get("name", "")).to_upper()
				var ph: String = str(ev.get("hint", "")).to_upper()
				var pc: Color = ev.get("color", COL_GOLD) if ev.get("color", COL_GOLD) is Color else COL_GOLD
				trigger_callout("%s · %s" % [pn, ph] if not ph.is_empty() else pn, pc, 4, 1.25)
			return Color(0.0, 0.0, 0.0, 0.0)
		"crew_promoted":
			var cname: String = str(ev.get("name", "CREW")).to_upper()
			var crank: String = str(ev.get("rank_title", "SENIOR")).to_upper()
			trigger_callout("PROMOTION! %s -> %s" % [cname, crank], COL_GOLD, 5, 2.0)
			return COL_GOLD
		"crew_celebrate":
			var c_nm: String = str(ev.get("name", "HANK")).to_upper()
			var c_ln: String = str(ev.get("line", "BOOM!"))
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "%s: %s" % [c_nm, c_ln], COL_GOLD, 20, 1.15, 3)
			return Color(0.0, 0.0, 0.0, 0.0)
	return Color(-1.0, 0.0, 0.0, 0.0)


func _handle_synergy_callout(ev: Dictionary, popups: FloatingPopupsScript) -> Color:
	var sid: String = str(ev.get("synergy_id", ""))
	var s_name: String = str(ev.get("name", sid)).to_upper()
	var s_phase: String = str(ev.get("phase", ""))
	var is_new: bool = bool(ev.get("newly_discovered", false))
	var b_scrap: float = float(ev.get("bonus_scrap", 0.0))
	var s_col: Color = COL_GOLD
	match sid:
		"THERMAL_FRACTURE": s_col = Color(1.0, 0.55, 0.26, 1.0)
		"HYDRO_ARC": s_col = Color(0.22, 0.91, 1.0, 1.0)
		"SINGULARITY_DETONATION": s_col = Color(0.72, 0.36, 1.0, 1.0)
		"MOLTEN_TUNNELER": s_col = Color(1.0, 0.37, 0.10, 1.0)
		"CRYO_SHATTER": s_col = Color(0.49, 0.94, 1.0, 1.0)
		"CLUSTER_BARRAGE": s_col = Color(1.0, 0.72, 0.18, 1.0)
	if is_new:
		trigger_callout("NEW SYNERGY DISCOVERED: %s!" % s_name, s_col, 7, 2.5)
	if is_new or s_phase != "implode":
		if popups != null and ev.has("pos"):
			var ptxt: String = "%s! +%s" % [s_name, BigNumScript.fmt(b_scrap)] if b_scrap > 0.0 else "%s!" % s_name
			popups.spawn_tagged(ev["pos"], ptxt, s_col, 26 if is_new else 24, 1.4 if is_new else 1.25, 4)
		return s_col
	return Color(0.0, 0.0, 0.0, 0.0)


func handle_event_callout(ev: Dictionary, rem_cores: int, plot_tier: int, popups: FloatingPopupsScript) -> Color:
	## Routes sim events to callouts, banners & floating popups.
	## Returns non-transparent hit-confirm Color if crosshair X should flash.
	var m_col: Color = _handle_milestone_event_callout(ev, popups)
	if m_col.r >= 0.0:
		return m_col
	var s_col: Color = _handle_spectacle_event_callout(ev, popups)
	if s_col.r >= 0.0:
		return s_col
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
				trigger_callout("SWEET SPOT!", COL_GOLD, 4, 0.90)
		"brick_break":
			var kind: int = int(ev.get("kind", 0))
			var combo_val: int = int(ev.get("combo", 0))
			var scrap_add: float = float(ev.get("scrap_add", ev.get("score_add", 0.0)))
			if popups != null and scrap_add > 0.0 and ev.has("pos"):
				popups.spawn_scrap(ev["pos"], scrap_add, kind == VoxelTypes.BrickKind.CORE)
			if kind == VoxelTypes.BrickKind.CORE:
				var cluster_done: bool = bool(ev.get("core_cluster_destroyed", false))
				var ev_rem: int = int(ev.get("remaining_cores", rem_cores))
				if cluster_done and (_last_announced_cores < 0 or ev_rem < _last_announced_cores):
					_last_announced_cores = ev_rem
					trigger_callout("FINAL CORE SHATTERED!" if ev_rem <= 0 else "CORE SHATTERED! %d LEFT" % ev_rem, Color(1.0, 0.26, 0.72, 1.0), 6, 1.25)
				return Color(1.0, 0.26, 0.72, 1.0)
			elif combo_val >= 25 and (combo_val % 25 == 0):
				trigger_callout("COMBO x%d!" % combo_val, COL_GOLD, 3, 0.85)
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
			if c_cnt >= 100:
				var mega_txt: String = "MEGA COLLAPSE! %d VOXELS · +%s" % [c_cnt, BigNumScript.fmt(c_scrap)] if c_scrap > 0.0 else "MEGA COLLAPSE! %d VOXELS" % c_cnt
				trigger_callout(mega_txt, COL_GOLD, 6, 1.40)
				return COL_GOLD
			elif popups != null and ev.has("pos") and (c_scrap > 0.0 or c_cnt >= 4):
				popups.spawn_collapse(ev["pos"], c_scrap, c_cnt)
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
		"rotor_detach":
			var r_col: Color = Color(0.96, 0.78, 0.28, 1.0) if bool(ev.get("is_brass", false)) else Color(0.74, 0.88, 0.98, 1.0)
			if popups != null and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "ROTOR LOOSE!", r_col, 22, 1.05, 3)
			return r_col
		"rotor_crash":
			var shred_cnt: int = int(ev.get("destroyed_count", 0))
			if popups != null and ev.has("pos") and shred_cnt > 0:
				popups.spawn_tagged(ev["pos"], "SHREDDED x%d!" % shred_cnt, Color(1.0, 0.56, 0.18, 1.0), 24, 1.15, 3)
			return Color(1.0, 0.56, 0.18, 1.0) if shred_cnt > 0 else Color(0.0, 0.0, 0.0, 0.0)
		"stage_expand":
			var spec := VoxelTypes.PlotTierSpec.for_tier(int(ev.get("plot_tier", plot_tier)))
			trigger_callout("PLOT EXPANDED: %s!" % spec.name.to_upper(), COL_GOLD, 6, 1.8)
		"ascension":
			trigger_callout("ASCENDED! +%d PERMITS · CREW & STIPEND READY!" % int(ev.get("permits_gained", 1)), COL_GOLD, 6, 2.0)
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
		"salvage_delivered":
			var s_amt: float = float(ev.get("scrap", 0.0))
			if popups != null and s_amt > 0.0 and ev.has("pos"):
				popups.spawn_tagged(ev["pos"], "+%s SALVAGE" % BigNumScript.fmt(s_amt), Color(0.28, 0.95, 0.56, 1.0), 19, 1.05, 2)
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
			_last_announced_cores = 0
			trigger_callout("FINAL CORE SHATTERED!", Color(1.0, 0.26, 0.72, 1.0), 6, 1.3)
			return Color(1.0, 0.26, 0.72, 1.0)
		"stage_clear":
			show_stage_summary(ev)
			trigger_callout("★ NEW RECORD! FORTRESS DEMOLISHED!" if bool(ev.get("is_new_record", false)) else "FORTRESS DEMOLISHED!", COL_GOLD if bool(ev.get("is_new_record", false)) else COL_GREEN, 6, 1.35)
	return Color.TRANSPARENT


func _build_banners() -> void:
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

	# Offline "THE DAILY SLUGGER" Miniature Front-Page Newspaper
	_offline_wrap = _make_center_band(0.14, 0.44)
	_offline_wrap.visible = false
	_offline_panel = PanelContainer.new()
	_offline_panel.custom_minimum_size = Vector2(620, 0)
	_offline_panel.add_theme_stylebox_override("panel", _make_style(Color(0.085, 0.078, 0.062, 0.97), COL_GOLD, 12, 2, 22, 12, 10))
	_offline_wrap.add_child(_offline_panel)

	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 5)
	_offline_panel.add_child(ov)
	var mast_row := HBoxContainer.new()
	mast_row.add_theme_constant_override("separation", 10)
	ov.add_child(mast_row)
	mast_row.add_child(_make_icon("upg_offline", 26))
	_offline_dateline = _make_label("THE DAILY SLUGGER  ·  SPECIAL EDITION", 12, COL_GOLD)
	_offline_dateline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mast_row.add_child(_offline_dateline)
	var dis_btn := _make_summary_btn("DISMISS", COL_GOLD)
	dis_btn.custom_minimum_size = Vector2(106, 34)
	dis_btn.add_theme_font_size_override("font_size", 14)
	dis_btn.pressed.connect(hide_offline_banner)
	mast_row.add_child(dis_btn)
	_offline_title = _make_label("CREW KEEPS DEMOLITION ROLLING!", 20, COL_TEXT)
	_offline_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ov.add_child(_offline_title)
	_offline_sub = _make_label("• AWAY 1h 00m · +0 SCRAP", 13, COL_GREEN)
	_offline_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ov.add_child(_offline_sub)
	_offline_kicker = _make_label("\"Management suspects excessive use of explosives.\"", 11, COL_GOLD)
	_offline_kicker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ov.add_child(_offline_kicker)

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

	# Post-Stage Destruction Summary Strip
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
	_summary_btn_row = HBoxContainer.new()
	_summary_btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_summary_btn_row.add_theme_constant_override("separation", 8)
	_summary_btn_row.visible = false
	sum_v.add_child(_summary_btn_row)
	var b_ins := _make_summary_btn("INSPECT RUINS", COL_CYAN)
	b_ins.pressed.connect(enter_ruin_inspection_mode)
	_summary_btn_row.add_child(b_ins)
	var b_wk := _make_summary_btn("WORKSHOP [TAB]", COL_GOLD)
	b_wk.pressed.connect(workshop_from_summary_requested.emit)
	_summary_btn_row.add_child(b_wk)
	var b_nxt := _make_summary_btn("NEXT STAGE [SPACE]", COL_GREEN)
	b_nxt.pressed.connect(func() -> void: hide_stage_summary(); next_stage_from_summary_requested.emit())
	_summary_btn_row.add_child(b_nxt)


func _build_callout_and_toast() -> void:
	# Dynamic Upper-Skyline Callout (clear of center building silhouette & crosshair)
	_callout_wrap = _make_center_band(0.12, 0.19)
	_callout_wrap.visible = false
	_callout_label = _make_label("SWEET SPOT!", 23, COL_GOLD)
	_callout_label.add_theme_constant_override("outline_size", 4)
	_callout_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.08, 0.95))
	_callout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout_label.custom_minimum_size.x = 660
	_callout_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_callout_wrap.add_child(_callout_label)

	# Achievement Toast (bottom-right)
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


func _build_clubhouse_dps_bar() -> void:
	_clubhouse_wrap = _make_center_band(0.84, 0.98)
	_clubhouse_wrap.visible = false
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_style(Color(0.036, 0.058, 0.12, 0.94), COL_CYAN, 12, 2, 22, 8, 6))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clubhouse_wrap.add_child(panel)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 3)
	panel.add_child(v)
	_clubhouse_title = _make_label("3D CLUBHOUSE & LIVE DPS DUMMY  ·  LMB / SPACE Swing  ·  A / D Orbit  ·  ESC Exit", 12, COL_GOLD)
	_clubhouse_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_clubhouse_title)
	_clubhouse_stats = _make_label("DPS 1s: 0  ·  DPS 5s: 0  ·  PEAK: 0  ·  LAST HIT: 0 (0 VOX)  ·  HITS: 0", 15, COL_CYAN)
	_clubhouse_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_clubhouse_stats)


func _build_demo_banner() -> void:
	_demo_wrap = _make_center_band(0.32, 0.50)
	_demo_wrap.visible = false
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_style(Color(0.06, 0.04, 0.14, 0.96), COL_GOLD, 14, 2, 28, 14, 8))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_demo_wrap.add_child(panel)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 5)
	panel.add_child(v)
	_demo_title = _make_label("NEXT FEST DEMO COMPLETE!", 24, COL_GOLD)
	_demo_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_demo_title)
	_demo_sub = _make_label("Wishlist Voxel Slugger on Steam to unlock the full campaign!", 14, COL_TEXT)
	_demo_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_demo_sub)


func _build_stage_intro_and_ruin_ui() -> void:
	_intro_wrap = _make_center_band(0.72, 0.85)
	_intro_wrap.visible = false
	_intro_panel = PanelContainer.new()
	_intro_panel.add_theme_stylebox_override("panel", _make_style(Color(0.038, 0.055, 0.112, 0.85), Color(0.6, 0.75, 1, 0.35), 10, 1, 22, 10, 2))
	_intro_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro_wrap.add_child(_intro_panel)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 2)
	iv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro_panel.add_child(iv)
	_intro_title = _make_label("STAGE 1  ·  TIMBER MILL", 20, COL_TEXT)
	_intro_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	iv.add_child(_intro_title)
	_intro_sub = _make_label("[SPACE / CLICK] SKIP", 11, COL_GOLD)
	_intro_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	iv.add_child(_intro_sub)

	_ruin_continue_wrap = MarginContainer.new()
	_ruin_continue_wrap.name = "RuinContinueWrap"
	_ruin_continue_wrap.anchor_left = 1.0
	_ruin_continue_wrap.anchor_right = 1.0
	_ruin_continue_wrap.anchor_top = 1.0
	_ruin_continue_wrap.anchor_bottom = 1.0
	_ruin_continue_wrap.offset_left = -274
	_ruin_continue_wrap.offset_top = -60
	_ruin_continue_wrap.offset_right = -18
	_ruin_continue_wrap.offset_bottom = -18
	_ruin_continue_wrap.visible = false
	add_child(_ruin_continue_wrap)
	var cont_btn := _make_summary_btn("CONTINUE TO NEXT STAGE [SPACE]", COL_GREEN)
	cont_btn.custom_minimum_size = Vector2(246, 36)
	cont_btn.pressed.connect(func() -> void: hide_stage_summary(); next_stage_from_summary_requested.emit())
	_ruin_continue_wrap.add_child(cont_btn)


func _make_summary_btn(txt: String, col: Color) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(126, 28)
	b.add_theme_font_size_override("font_size", 11)
	b.add_theme_color_override("font_color", col)
	b.add_theme_stylebox_override("normal", _make_style(Color(0.06, 0.10, 0.19, 0.94), col, 7, 1, 10, 4))
	return b


func _make_center_band(top_a: float, bot_a: float) -> CenterContainer:
	var c := CenterContainer.new()
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = top_a
	c.anchor_bottom = bot_a
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c


func _make_icon(icon_id: String, sz: int) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = IconFactoryScript.get_icon(icon_id)
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(sz, sz)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


static func _make_style(bg: Color, border: Color, radius: int, border_w: int, pad_x: int, pad_y: int, shadow_sz: int = 0) -> StyleBoxFlat:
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
