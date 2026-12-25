class_name BattingCagePanel
extends CanvasLayer

## Milestone 20: Non-blocking Batting Cage Sandbox HUD Bar & A vs B Telemetry.
## Visible ONLY during GameModeController.Mode.BATTING_CAGE.
## Crisp at 1280x800; zero per-frame allocations; zero dynamic dispatch.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

signal stage_selected(stage_idx: int)
signal unlimited_balls_toggled(enabled: bool)
signal element_selected(elem: int)
signal slow_mo_selected(scale: float)
signal preset_load_requested(slot_idx: int)
signal reset_structure_requested
signal capture_baseline_requested
signal clear_baseline_requested
signal exit_cage_requested

const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_RED := Color(1.0, 0.36, 0.36, 1.0)
const COL_MUTED := Color(0.65, 0.75, 0.88, 1.0)

const ELEM_NAMES: PackedStringArray = ["LOADOUT", "STD", "FIRE", "FROST", "SHOCK", "POISON", "VOID"]
const SLOW_SCALES: PackedFloat32Array = [1.0, 0.5, 0.25]
const SLOW_LABELS: PackedStringArray = ["1.0x", "0.5x", "0.25x"]

var _active: bool = false
var _stages: Array[Dictionary] = []
var _stage_pos: int = 0
var _unlimited: bool = true
var _forced_elem: int = -1
var _slow_mo: float = 1.0

var _root: Control
var _stage_lbl: Label
var _unlim_btn: Button
var _elem_btns: Array[Button] = []
var _slow_btns: Array[Button] = []
var _stats_lbl: Label
var _delta_lbl: Label
var _clear_a_btn: Button
var _sb_on: StyleBoxFlat
var _sb_off: StyleBoxFlat


func _ready() -> void:
	layer = 16
	_sb_on = Club.box(Color(0.10, 0.28, 0.38, 0.96), COL_GOLD, 6, 3, 2)
	_sb_off = Club.box(Color(0.06, 0.09, 0.16, 0.92), Club.LINE, 6, 3, 1)
	_build_ui()
	_root.visible = false


func is_cage_active() -> bool:
	return _active


func set_cage_active(active: bool, stages: Array[Dictionary] = []) -> void:
	_active = active
	if not stages.is_empty():
		_stages = stages
		_stage_pos = clampi(_stage_pos, 0, _stages.size() - 1)
	if _root != null:
		_root.visible = _active
	_refresh_stage_label()


func sync_from_snapshot(snap: Dictionary, comp: Dictionary = {}) -> void:
	if not _active or _root == null:
		return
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
	_root.name = "BattingCageRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_left_controls()
	_build_right_telemetry()


func _build_left_controls() -> void:
	var pan := PanelContainer.new()
	pan.name = "CageControlsPanel"
	pan.offset_left = 14
	pan.offset_top = 114
	pan.offset_right = 468
	pan.offset_bottom = 232
	pan.add_theme_stylebox_override("panel", Club.box(Club.NAVY, COL_GOLD, 10, 7, 2))
	_root.add_child(pan)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	pan.add_child(v)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	v.add_child(hdr)
	var ttl := Club.label("BATTING CAGE SANDBOX", 12, COL_GOLD)
	ttl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(ttl)
	var rst := _make_small_btn("RESET", 56, false)
	rst.pressed.connect(reset_structure_requested.emit)
	hdr.add_child(rst)
	var ext := _make_small_btn("EXIT [ESC]", 74, false)
	ext.pressed.connect(exit_cage_requested.emit)
	hdr.add_child(ext)

	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 4)
	v.add_child(r1)
	var prev_b := _make_small_btn("<", 24, false)
	prev_b.pressed.connect(func() -> void: _cycle_stage(-1))
	r1.add_child(prev_b)
	_stage_lbl = Club.label("STAGE 1", 10, COL_CYAN)
	_stage_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	r1.add_child(_stage_lbl)
	var next_b := _make_small_btn(">", 24, false)
	next_b.pressed.connect(func() -> void: _cycle_stage(1))
	r1.add_child(next_b)

	_unlim_btn = _make_small_btn("UNLIMITED: ON", 98, true)
	_unlim_btn.pressed.connect(func() -> void: unlimited_balls_toggled.emit(not _unlimited))
	r1.add_child(_unlim_btn)

	_slow_btns.clear()
	for i: int in range(SLOW_SCALES.size()):
		var sc: float = SLOW_SCALES[i]
		var sb := _make_small_btn(SLOW_LABELS[i], 40, is_equal_approx(sc, 1.0))
		sb.pressed.connect(func() -> void: slow_mo_selected.emit(sc))
		r1.add_child(sb)
		_slow_btns.append(sb)

	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 3)
	v.add_child(r2)
	_elem_btns.clear()
	for i: int in range(ELEM_NAMES.size()):
		var e_val: int = i - 1
		var eb := _make_small_btn(ELEM_NAMES[i], 46 if i > 0 else 58, i == 0)
		eb.pressed.connect(func() -> void: element_selected.emit(e_val))
		r2.add_child(eb)
		_elem_btns.append(eb)
	for p_idx: int in range(3):
		var pb := _make_small_btn("P%d" % (p_idx + 1), 28, false)
		pb.pressed.connect(func() -> void: preset_load_requested.emit(p_idx))
		r2.add_child(pb)


func _build_right_telemetry() -> void:
	var pan := PanelContainer.new()
	pan.name = "CageTelemetryPanel"
	pan.anchor_left = 1.0
	pan.anchor_right = 1.0
	pan.offset_left = -388
	pan.offset_top = 114
	pan.offset_right = -14
	pan.offset_bottom = 204
	pan.add_theme_stylebox_override("panel", Club.box(Club.NAVY, COL_CYAN, 10, 7, 2))
	_root.add_child(pan)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	pan.add_child(v)

	_stats_lbl = Club.label("DPS 0  ·  VOX/S 0.0  ·  PEAK 0  ·  SYN 0", 11, Club.PAPER)
	v.add_child(_stats_lbl)

	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 6)
	v.add_child(brow)
	var cap_b := _make_small_btn("CAPTURE BASELINE A", 142, true)
	cap_b.pressed.connect(capture_baseline_requested.emit)
	brow.add_child(cap_b)
	_clear_a_btn = _make_small_btn("CLEAR A", 64, false)
	_clear_a_btn.visible = false
	_clear_a_btn.pressed.connect(clear_baseline_requested.emit)
	brow.add_child(_clear_a_btn)

	_delta_lbl = Club.label("A vs B: +0.0% DPS  |  +0.0% VOX/S", 11, COL_GREEN)
	_delta_lbl.visible = false
	v.add_child(_delta_lbl)


func _make_small_btn(txt: String, min_w: int, active: bool) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(min_w, 24)
	b.add_theme_font_size_override("font_size", 10)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", _sb_on if active else _sb_off)
	return b
