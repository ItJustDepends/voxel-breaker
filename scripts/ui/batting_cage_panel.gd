class_name BattingCagePanel
extends CanvasLayer

## Milestone 27A: 3-Tab "THE TRAINING GROUNDS" UI with Dedicated Ballpark Scoreboard HUD
## (Batting Practice & Home Run Derby sit cleanly in the top ballpark band y=10..112 with
## zero Career HUD clutter; Demolition Lab preserves all M20 sandbox controls at y=114).
## Inline 5-color semantic palette (zero external UI theme dependency); 0 allocs; 0 leaks.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")

signal stage_selected(stage_idx: int)
signal unlimited_balls_toggled(enabled: bool)
signal element_selected(elem: int)
signal slow_mo_selected(scale: float)
signal preset_load_requested(slot_idx: int)
signal reset_structure_requested
signal capture_baseline_requested
signal clear_baseline_requested
signal exit_cage_requested
signal activity_selected(activity: int)
signal pitch_now_requested
signal new_derby_round_requested

const COL_BG := Color(0.042, 0.058, 0.112, 0.94)
const COL_PANEL := Color(0.068, 0.095, 0.168, 0.95)
const COL_BORDER := Color(0.24, 0.44, 0.68, 0.80)
const COL_GOLD := Color(1.0, 0.808, 0.341, 1.0)
const COL_GREEN := Color(0.282, 0.949, 0.561, 1.0)
const COL_INFO := Color(0.408, 0.784, 1.0, 1.0)
const COL_PURPLE := Color(0.722, 0.486, 1.0, 1.0)
const COL_RED := Color(1.0, 0.353, 0.373, 1.0)
const COL_TEXT := Color(0.96, 0.97, 1.0, 1.0)
const COL_MUTED := Color(0.65, 0.75, 0.88, 1.0)

const TAB_NAMES: PackedStringArray = ["BATTING PRACTICE", "HOME RUN DERBY", "DEMOLITION LAB"]
const ELEM_NAMES: PackedStringArray = ["LOADOUT", "STD", "FIRE", "FROST", "SHOCK", "POISON", "VOID"]
const SLOW_SCALES: PackedFloat32Array = [1.0, 0.5, 0.25]
const SLOW_LABELS: PackedStringArray = ["1.0x", "0.5x", "0.25x"]
const MEDAL_LABELS: PackedStringArray = ["NO MEDAL", "BRONZE MEDAL", "SILVER MEDAL", "★ GOLD MEDAL ★"]

var _active: bool = false
var _active_tab: int = 0
var _stages: Array[Dictionary] = []
var _stage_pos: int = 0
var _unlimited: bool = true
var _forced_elem: int = -1
var _slow_mo: float = 1.0
var _derby_complete: bool = false

var _root: Control
var _nav_panel: PanelContainer
var _scoreboard_panel: PanelContainer
var _mastery_panel: PanelContainer
var _tab_btns: Array[Button] = []
var _bp_box: VBoxContainer
var _derby_box: VBoxContainer
var _lab_box: VBoxContainer
var _lab_telemetry_panel: PanelContainer

# Tab 0: Batting Practice (Top-Center Scoreboard + Top-Right Mastery Pill)
var _bp_pitch_lbl: Label
var _bp_grade_lbl: Label
var _bp_streak_lbl: Label
var _bp_mastery_lbl: Label
var _pitch_now_btn: Button
var _new_round_btn: Button

# Tab 1: Home Run Derby (Top-Center Scoreboard + Medal Summary Card)
var _derby_status_lbl: Label
var _derby_score_lbl: Label
var _derby_medals_lbl: Label
var _derby_summary_panel: PanelContainer
var _derby_summary_lbl: Label

# Tab 2: Demolition Lab
var _stage_lbl: Label
var _unlim_btn: Button
var _elem_btns: Array[Button] = []
var _slow_btns: Array[Button] = []
var _stats_lbl: Label
var _delta_lbl: Label
var _clear_a_btn: Button

var _sb_on: StyleBoxFlat
var _sb_off: StyleBoxFlat
var _sb_gold_cta: StyleBoxFlat


func _ready() -> void:
	layer = 16
	_sb_on = _make_style(Color(0.10, 0.26, 0.38, 0.96), COL_GOLD, 6, 2, 7, 3)
	_sb_off = _make_style(Color(0.06, 0.09, 0.16, 0.92), COL_BORDER, 6, 1, 7, 3)
	_sb_gold_cta = _make_style(Color(0.28, 0.20, 0.04, 0.98), COL_GOLD, 7, 2, 10, 4)
	_build_ui()
	_root.visible = false


func is_cage_active() -> bool:
	return _active


func get_active_tab() -> int:
	return _active_tab


func get_grade_label_text() -> String:
	return _bp_grade_lbl.text if _bp_grade_lbl != null else ""


func get_derby_status_text() -> String:
	return _derby_status_lbl.text if _derby_status_lbl != null else ""


func get_mastery_label_text() -> String:
	return _bp_mastery_lbl.text if _bp_mastery_lbl != null else ""


func is_derby_summary_visible() -> bool:
	return _derby_summary_panel != null and _derby_summary_panel.visible


func is_lab_telemetry_visible() -> bool:
	return _lab_telemetry_panel != null and _lab_telemetry_panel.visible


func set_cage_active(active: bool, stages: Array[Dictionary] = []) -> void:
	_active = active
	if not stages.is_empty():
		_stages = stages
		_stage_pos = clampi(_stage_pos, 0, _stages.size() - 1)
	if _root != null:
		_root.visible = _active
	_refresh_stage_label()
	_apply_tab_visibility()


func sync_from_snapshot(snap: Dictionary, comp: Dictionary = {}, mastery: Dictionary = {}) -> void:
	if not _active or _root == null:
		return
	var next_tab: int = clampi(int(snap.get("activity", 2)), 0, 2)
	if next_tab != _active_tab:
		_active_tab = next_tab
		_apply_tab_visibility()
	_sync_practice(snap, mastery)
	_sync_derby(snap)
	_sync_lab(snap, comp)


func _select_tab(tab_idx: int) -> void:
	var clamped: int = clampi(tab_idx, 0, 2)
	_active_tab = clamped
	_apply_tab_visibility()
	activity_selected.emit(clamped)


func _apply_tab_visibility() -> void:
	var in_ballpark: bool = (_active_tab != 2)
	if _nav_panel != null:
		if in_ballpark:
			_nav_panel.offset_left = 14
			_nav_panel.offset_top = 10
			_nav_panel.offset_right = 398
			_nav_panel.offset_bottom = 92
		else:
			_nav_panel.offset_left = 14
			_nav_panel.offset_top = 114
			_nav_panel.offset_right = 510
			_nav_panel.offset_bottom = 264
	if _scoreboard_panel != null:
		_scoreboard_panel.visible = in_ballpark
	if _mastery_panel != null:
		_mastery_panel.visible = in_ballpark
	if _bp_box != null:
		_bp_box.visible = (_active_tab == 0)
	if _derby_box != null:
		_derby_box.visible = (_active_tab == 1)
	if _derby_summary_panel != null:
		_derby_summary_panel.visible = (_active_tab == 1 and _derby_complete)
	if _pitch_now_btn != null:
		_pitch_now_btn.visible = (_active_tab == 0)
	if _new_round_btn != null:
		_new_round_btn.visible = (_active_tab == 1)
	if _lab_box != null:
		_lab_box.visible = (_active_tab == 2)
	if _lab_telemetry_panel != null:
		_lab_telemetry_panel.visible = (_active_tab == 2)
	for i: int in range(_tab_btns.size()):
		var on: bool = (i == _active_tab)
		_tab_btns[i].add_theme_stylebox_override("normal", _sb_on if on else _sb_off)
		_tab_btns[i].add_theme_color_override("font_color", COL_GOLD if on else COL_INFO)


func _sync_practice(snap: Dictionary, mastery: Dictionary) -> void:
	var p_name: String = str(snap.get("bp_last_pitch_name", "FASTBALL")).to_upper()
	var p_mph: int = maxi(40, int(snap.get("pitch_speed_mph", 88)))
	var p_state: int = int(snap.get("pitch_state", 0))
	var state_str: String = "WINDING UP!" if p_state == 1 else ("IN FLIGHT!" if p_state == 2 else ("CRUSHED!" if p_state == 3 else "READY"))
	_bp_pitch_lbl.text = "%s  ·  %d MPH  ·  %s" % [p_name, p_mph, state_str]
	_bp_pitch_lbl.add_theme_color_override("font_color", COL_GOLD if p_state == 1 else (COL_GREEN if p_state == 2 else COL_INFO))

	var grade: String = str(snap.get("bp_last_grade", "")).to_upper()
	var mph: float = float(snap.get("bp_last_exit_mph", 0.0))
	var dist_ft: float = float(snap.get("bp_last_distance_ft", 0.0))
	if grade.is_empty():
		_bp_grade_lbl.text = "STEP UP TO THE PLATE  ·  SWING [LMB / SPACE]"
		_bp_grade_lbl.add_theme_color_override("font_color", COL_INFO)
	elif grade == "MISS":
		_bp_grade_lbl.text = "MISS  ·  TIMING RESET"
		_bp_grade_lbl.add_theme_color_override("font_color", COL_RED)
	else:
		_bp_grade_lbl.text = "%s!  ·  %.0f MPH  ·  %.0f FT" % [grade, mph, dist_ft]
		var gcol: Color = COL_GREEN if (grade.contains("PERFECT") or grade.contains("SWEET")) else COL_GOLD
		_bp_grade_lbl.add_theme_color_override("font_color", gcol)

	var hits: int = maxi(0, int(snap.get("bp_hits", 0)))
	var sweets: int = maxi(0, int(snap.get("bp_sweet_spots", 0)))
	var streak: int = maxi(0, int(snap.get("bp_streak", 0)))
	var best_s: int = maxi(0, int(snap.get("bp_best_streak", 0)))
	var sw_pct: int = int(roundf((float(sweets) / float(maxi(1, hits))) * 100.0)) if hits > 0 else 0
	_bp_streak_lbl.text = "STREAK %d  ·  BEST %d  ·  SWEET %d%%" % [streak, best_s, sw_pct]

	var rk: int = int(mastery.get("mastery_rank", 0))
	var hof: bool = bool(mastery.get("hall_of_fame", rk >= 5))
	var sw_pct_b: int = int(roundf((float(mastery.get("swing_power_mult", 1.0)) - 1.0) * 100.0))
	var sc_pct_b: int = int(roundf((float(mastery.get("manual_scrap_mult", 1.0)) - 1.0) * 100.0))
	if hof:
		_bp_mastery_lbl.text = "★ HALL OF FAME ★  ·  +%d%% SWING  ·  +%d%% SCRAP" % [sw_pct_b, sc_pct_b]
	else:
		_bp_mastery_lbl.text = "MASTERY RANK %d/5  ·  +%d%% SWING  ·  +%d%% SCRAP" % [rk, sw_pct_b, sc_pct_b]


func _sync_derby(snap: Dictionary) -> void:
	var p_num: int = int(snap.get("derby_pitch_num", 0))
	var p_tot: int = maxi(1, int(snap.get("derby_total_pitches", 10)))
	var d_score: int = int(snap.get("derby_score", 0))
	var d_hr: int = int(snap.get("derby_home_runs", 0))
	var d_long: float = float(snap.get("derby_longest_ft", 0.0))
	var d_vox: int = int(snap.get("derby_total_voxels", 0))
	var d_medal: int = clampi(int(snap.get("derby_medal", 0)), 0, 3)
	_derby_complete = bool(snap.get("derby_round_complete", false))

	_derby_status_lbl.text = "HOME RUN DERBY  ·  PITCH %d / %d" % [p_num, p_tot]
	_derby_score_lbl.text = "SCORE %s  ·  HR %d  ·  LONGEST %.0f FT  ·  VOX %d" % [
		BigNumScript.fmt(float(d_score)), d_hr, d_long, d_vox
	]
	_derby_medals_lbl.text = "BRONZE 9K  ·  SILVER 16K  ·  GOLD 22K  (%s)" % MEDAL_LABELS[d_medal]
	var m_col: Color = COL_GOLD if d_medal >= 3 else (COL_INFO if d_medal == 2 else (COL_GREEN if d_medal == 1 else COL_MUTED))
	_derby_medals_lbl.add_theme_color_override("font_color", m_col)

	_derby_summary_panel.visible = (_active_tab == 1 and _derby_complete)
	if _derby_complete:
		var trail_note: String = "  ·  GOLD TRAIL UNLOCKED!" if d_medal >= 3 else ""
		_derby_summary_lbl.text = "ROUND COMPLETE: %s  ·  SCORE %s  ·  LONG %.0f FT%s" % [
			MEDAL_LABELS[d_medal], BigNumScript.fmt(float(d_score)), d_long, trail_note
		]


func _sync_lab(snap: Dictionary, comp: Dictionary) -> void:
	var st_idx: int = int(snap.get("stage_idx", 0))
	for i: int in range(_stages.size()):
		if int(_stages[i].get("stage_idx", -1)) == st_idx:
			_stage_pos = i
			break
	_refresh_stage_label()

	var unlim: bool = bool(snap.get("unlimited_balls", true))
	if unlim != _unlimited:
		_unlimited = unlim
		_unlim_btn.text = "UNLIMITED: ON" if _unlimited else "UNLIMITED: OFF"
		_unlim_btn.add_theme_stylebox_override("normal", _sb_on if _unlimited else _sb_off)

	var fe: int = int(snap.get("forced_element", -1))
	if fe != _forced_elem:
		_forced_elem = fe
		for i: int in range(_elem_btns.size()):
			_elem_btns[i].add_theme_stylebox_override("normal", _sb_on if (i - 1) == _forced_elem else _sb_off)

	var sm: float = float(snap.get("slow_mo_scale", 1.0))
	if not is_equal_approx(sm, _slow_mo):
		_slow_mo = sm
		for i: int in range(_slow_btns.size()):
			_slow_btns[i].add_theme_stylebox_override("normal", _sb_on if is_equal_approx(SLOW_SCALES[i], _slow_mo) else _sb_off)

	var dps: float = float(snap.get("dps", 0.0))
	var vps: float = float(snap.get("voxels_per_sec", 0.0))
	var pk: float = float(snap.get("peak_dps", 0.0))
	var syn: int = int(snap.get("synergies_triggered", 0))
	_stats_lbl.text = "DPS %s  ·  VOX/S %.1f  ·  PEAK %s  ·  SYN %d" % [
		BigNumScript.fmt(dps), vps, BigNumScript.fmt(pk), syn
	]

	var has_b: bool = bool(comp.get("has_baseline", false))
	_delta_lbl.visible = has_b
	_clear_a_btn.visible = has_b
	if has_b:
		var dd: float = float(comp.get("dps_delta_pct", 0.0))
		var vd: float = float(comp.get("vps_delta_pct", 0.0))
		_delta_lbl.text = "A vs B: %+.1f%% DPS  |  %+.1f%% VOX/S" % [dd, vd]
		_delta_lbl.add_theme_color_override("font_color", COL_GREEN if dd >= 0.0 else COL_RED)


func _refresh_stage_label() -> void:
	if _stage_lbl == null:
		return
	if _stages.is_empty():
		_stage_lbl.text = "STAGE 1"
		return
	var s: Dictionary = _stages[clampi(_stage_pos, 0, _stages.size() - 1)]
	var idx: int = int(s.get("stage_idx", 0))
	var nm: String = str(s.get("name", "Stage %d" % (idx + 1)))
	_stage_lbl.text = "#%d %s" % [idx + 1, nm.to_upper()]


func _cycle_stage(dir: int) -> void:
	if _stages.is_empty():
		return
	_stage_pos = posmod(_stage_pos + dir, _stages.size())
	_refresh_stage_label()
	stage_selected.emit(int(_stages[_stage_pos].get("stage_idx", 0)))


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "TrainingGroundsRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_nav_panel = PanelContainer.new()
	_nav_panel.name = "TrainingGroundsPanel"
	_nav_panel.offset_left = 14
	_nav_panel.offset_top = 10
	_nav_panel.offset_right = 398
	_nav_panel.offset_bottom = 92
	_nav_panel.add_theme_stylebox_override("panel", _make_style(COL_BG, COL_GOLD, 10, 2, 10, 7))
	_root.add_child(_nav_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_nav_panel.add_child(v)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	v.add_child(hdr)
	var ttl := _make_label("THE TRAINING GROUNDS", 13, COL_GOLD)
	ttl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(ttl)
	var ext := _make_btn("EXIT [ESC]", 78, false)
	ext.pressed.connect(exit_cage_requested.emit)
	hdr.add_child(ext)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 4)
	v.add_child(tab_row)
	_tab_btns.clear()
	for i: int in range(TAB_NAMES.size()):
		var tb := _make_btn(TAB_NAMES[i], 0, i == 0)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tid: int = i
		tb.pressed.connect(func() -> void: _select_tab(tid))
		tab_row.add_child(tb)
		_tab_btns.append(tb)

	_build_lab_tab(v)
	_build_ballpark_scoreboard()
	_build_mastery_pill()
	_build_right_telemetry()
	_apply_tab_visibility()


func _build_ballpark_scoreboard() -> void:
	_scoreboard_panel = PanelContainer.new()
	_scoreboard_panel.name = "BallparkScoreboardPanel"
	_scoreboard_panel.anchor_left = 0.5
	_scoreboard_panel.anchor_right = 0.5
	_scoreboard_panel.offset_left = -226
	_scoreboard_panel.offset_top = 10
	_scoreboard_panel.offset_right = 226
	_scoreboard_panel.offset_bottom = 112
	_scoreboard_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scoreboard_panel.add_theme_stylebox_override("panel", _make_style(COL_BG, COL_GOLD, 12, 2, 14, 8))
	_root.add_child(_scoreboard_panel)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 4)
	sv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scoreboard_panel.add_child(sv)

	_bp_box = VBoxContainer.new()
	_bp_box.add_theme_constant_override("separation", 3)
	_bp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.add_child(_bp_box)
	_bp_pitch_lbl = _make_label("FASTBALL  ·  88 MPH  ·  READY", 12, COL_INFO)
	_bp_pitch_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bp_box.add_child(_bp_pitch_lbl)
	_bp_grade_lbl = _make_label("STEP UP TO THE PLATE  ·  SWING [LMB / SPACE]", 16, COL_GREEN)
	_bp_grade_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bp_box.add_child(_bp_grade_lbl)
	_bp_streak_lbl = _make_label("STREAK 0  ·  BEST 0  ·  SWEET 0%", 12, COL_TEXT)
	_bp_streak_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bp_box.add_child(_bp_streak_lbl)

	_derby_box = VBoxContainer.new()
	_derby_box.add_theme_constant_override("separation", 3)
	_derby_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.add_child(_derby_box)
	_derby_status_lbl = _make_label("HOME RUN DERBY  ·  PITCH 0 / 10", 12, COL_GOLD)
	_derby_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_derby_box.add_child(_derby_status_lbl)
	_derby_score_lbl = _make_label("SCORE 0  ·  HR 0  ·  LONGEST 0 FT  ·  VOX 0", 15, COL_TEXT)
	_derby_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_derby_box.add_child(_derby_score_lbl)
	_derby_medals_lbl = _make_label("BRONZE 9K  ·  SILVER 16K  ·  GOLD 22K  (NO MEDAL)", 11, COL_MUTED)
	_derby_medals_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_derby_box.add_child(_derby_medals_lbl)

	_derby_summary_panel = PanelContainer.new()
	_derby_summary_panel.name = "DerbyMedalSummaryCard"
	_derby_summary_panel.anchor_left = 0.5
	_derby_summary_panel.anchor_right = 0.5
	_derby_summary_panel.offset_left = -226
	_derby_summary_panel.offset_top = 118
	_derby_summary_panel.offset_right = 226
	_derby_summary_panel.offset_bottom = 172
	_derby_summary_panel.visible = false
	_derby_summary_panel.add_theme_stylebox_override("panel", _make_style(COL_PANEL, COL_GOLD, 10, 2, 14, 8))
	_root.add_child(_derby_summary_panel)
	_derby_summary_lbl = _make_label("ROUND COMPLETE!", 13, COL_GOLD)
	_derby_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_derby_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_derby_summary_panel.add_child(_derby_summary_lbl)


func _build_mastery_pill() -> void:
	_mastery_panel = PanelContainer.new()
	_mastery_panel.name = "TrainingMasteryPill"
	_mastery_panel.anchor_left = 1.0
	_mastery_panel.anchor_right = 1.0
	_mastery_panel.offset_left = -398
	_mastery_panel.offset_top = 10
	_mastery_panel.offset_right = -14
	_mastery_panel.offset_bottom = 96
	_mastery_panel.add_theme_stylebox_override("panel", _make_style(COL_BG, COL_PURPLE, 10, 2, 10, 7))
	_root.add_child(_mastery_panel)

	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 6)
	_mastery_panel.add_child(mv)

	_bp_mastery_lbl = _make_label("MASTERY RANK 0/5  ·  +0% SWING  ·  +0% SCRAP", 11, COL_PURPLE)
	_bp_mastery_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mv.add_child(_bp_mastery_lbl)

	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 6)
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	mv.add_child(brow)
	_pitch_now_btn = _make_btn("PITCH NOW", 124, true)
	_pitch_now_btn.add_theme_stylebox_override("normal", _sb_gold_cta)
	_pitch_now_btn.pressed.connect(pitch_now_requested.emit)
	brow.add_child(_pitch_now_btn)
	_new_round_btn = _make_btn("NEW 10-PITCH ROUND", 168, true)
	_new_round_btn.add_theme_stylebox_override("normal", _sb_gold_cta)
	_new_round_btn.pressed.connect(new_derby_round_requested.emit)
	brow.add_child(_new_round_btn)
	var rbtn := _make_btn("RESET", 76, false)
	rbtn.pressed.connect(reset_structure_requested.emit)
	brow.add_child(rbtn)


func _build_lab_tab(parent: VBoxContainer) -> void:
	_lab_box = VBoxContainer.new()
	_lab_box.add_theme_constant_override("separation", 5)
	parent.add_child(_lab_box)

	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 4)
	_lab_box.add_child(r1)
	var prev_b := _make_btn("<", 24, false)
	prev_b.pressed.connect(func() -> void: _cycle_stage(-1))
	r1.add_child(prev_b)
	_stage_lbl = _make_label("STAGE 1", 10, COL_INFO)
	_stage_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	r1.add_child(_stage_lbl)
	var next_b := _make_btn(">", 24, false)
	next_b.pressed.connect(func() -> void: _cycle_stage(1))
	r1.add_child(next_b)
	_unlim_btn = _make_btn("UNLIMITED: ON", 96, true)
	_unlim_btn.pressed.connect(func() -> void: unlimited_balls_toggled.emit(not _unlimited))
	r1.add_child(_unlim_btn)
	_slow_btns.clear()
	for i: int in range(SLOW_SCALES.size()):
		var sc: float = SLOW_SCALES[i]
		var sb := _make_btn(SLOW_LABELS[i], 38, is_equal_approx(sc, 1.0))
		sb.pressed.connect(func() -> void: slow_mo_selected.emit(sc))
		r1.add_child(sb)
		_slow_btns.append(sb)
	var rst := _make_btn("RESET", 50, false)
	rst.pressed.connect(reset_structure_requested.emit)
	r1.add_child(rst)

	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 3)
	_lab_box.add_child(r2)
	_elem_btns.clear()
	for i: int in range(ELEM_NAMES.size()):
		var e_val: int = i - 1
		var eb := _make_btn(ELEM_NAMES[i], 46 if i > 0 else 58, i == 0)
		eb.pressed.connect(func() -> void: element_selected.emit(e_val))
		r2.add_child(eb)
		_elem_btns.append(eb)
	for p_idx: int in range(3):
		var pb := _make_btn("P%d" % (p_idx + 1), 28, false)
		pb.pressed.connect(func() -> void: preset_load_requested.emit(p_idx))
		r2.add_child(pb)


func _build_right_telemetry() -> void:
	_lab_telemetry_panel = PanelContainer.new()
	_lab_telemetry_panel.name = "CageTelemetryPanel"
	_lab_telemetry_panel.anchor_left = 1.0
	_lab_telemetry_panel.anchor_right = 1.0
	_lab_telemetry_panel.offset_left = -388
	_lab_telemetry_panel.offset_top = 114
	_lab_telemetry_panel.offset_right = -14
	_lab_telemetry_panel.offset_bottom = 204
	_lab_telemetry_panel.add_theme_stylebox_override("panel", _make_style(COL_BG, COL_INFO, 10, 2, 10, 7))
	_root.add_child(_lab_telemetry_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	_lab_telemetry_panel.add_child(v)

	_stats_lbl = _make_label("DPS 0  ·  VOX/S 0.0  ·  PEAK 0  ·  SYN 0", 11, COL_TEXT)
	v.add_child(_stats_lbl)

	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 6)
	v.add_child(brow)
	var cap_b := _make_btn("CAPTURE BASELINE A", 142, true)
	cap_b.pressed.connect(capture_baseline_requested.emit)
	brow.add_child(cap_b)
	_clear_a_btn = _make_btn("CLEAR A", 64, false)
	_clear_a_btn.visible = false
	_clear_a_btn.pressed.connect(clear_baseline_requested.emit)
	brow.add_child(_clear_a_btn)

	_delta_lbl = _make_label("A vs B: +0.0% DPS  |  +0.0% VOX/S", 11, COL_GREEN)
	_delta_lbl.visible = false
	v.add_child(_delta_lbl)


func _make_label(txt: String, sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_btn(txt: String, min_w: int, active: bool) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(min_w, 24)
	b.add_theme_font_size_override("font_size", 10)
	b.add_theme_color_override("font_color", COL_GOLD if active else COL_TEXT)
	b.add_theme_stylebox_override("normal", _sb_on if active else _sb_off)
	return b


static func _make_style(bg: Color, border: Color, radius: int, border_w: int, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb
