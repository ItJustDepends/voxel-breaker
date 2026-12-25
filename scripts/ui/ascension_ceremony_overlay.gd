class_name AscensionCeremonyOverlay
extends CanvasLayer

## Milestone 22: Theatrical Multi-Stage Ascension Ceremony Overlay.
## Dims the stadium, presents Previous vs Current Run Comparison, and lets the
## player take the final Ascension swing (with Space skip after first viewing
## or instant reveal under Reduced Motion). Zero per-frame allocations.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

signal ceremony_dim_changed(dim_t: float)
signal ceremony_confirmed
signal ceremony_cancelled

const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_MUTED := Color(0.65, 0.75, 0.88, 1.0)

const STAGE1_END: float = 0.75
const STAGE2_END: float = 1.55

var _open: bool = false
var _elapsed: float = 0.0
var _stage: int = 0
var _has_viewed_before: bool = false
var _reduced_motion: bool = false
var _dim_sent: float = 0.0

var _root: Control
var _curtain: ColorRect
var _panel: PanelContainer
var _title_lbl: Label
var _sub_lbl: Label
var _comp_box: VBoxContainer
var _comp_rows: Array[Dictionary] = []
var _first_run_lbl: Label
var _gain_lbl: Label
var _action_row: HBoxContainer
var _confirm_btn: Button
var _skip_btn: Button


func _ready() -> void:
	layer = 22
	_build_ui()
	_root.visible = false


func is_open() -> bool:
	return _open


func open_ceremony(preview: Dictionary, comparison: Dictionary, has_viewed_before: bool = false, reduced_motion: bool = false) -> void:
	_open = true
	_elapsed = 0.0
	_stage = 1
	_has_viewed_before = has_viewed_before
	_reduced_motion = reduced_motion
	_populate_content(preview, comparison)
	_root.visible = true
	_skip_btn.visible = _has_viewed_before and not _reduced_motion
	if _reduced_motion:
		skip_animation()
	else:
		_comp_box.visible = false
		_action_row.visible = false
		_set_dim(0.25)


func close_ceremony() -> void:
	if not _open:
		return
	_open = false
	_stage = 0
	if _root != null:
		_root.visible = false
	_set_dim(0.0)


func skip_animation() -> void:
	if not _open:
		return
	_elapsed = STAGE2_END + 0.1
	_stage = 3
	_set_dim(0.85)
	_comp_box.visible = true
	_action_row.visible = true
	_skip_btn.visible = false


func confirm_ascension() -> void:
	if not _open:
		return
	close_ceremony()
	ceremony_confirmed.emit()


func _cancel_ceremony() -> void:
	if not _open:
		return
	close_ceremony()
	ceremony_cancelled.emit()


func _process(delta: float) -> void:
	if not _open or _stage >= 3:
		return
	_elapsed += delta
	var target_dim: float = clampf(_elapsed / STAGE1_END, 0.0, 1.0) * 0.85
	_set_dim(target_dim)
	if _stage == 1 and _elapsed >= STAGE1_END:
		_stage = 2
		_comp_box.visible = true
	if _stage == 2 and _elapsed >= STAGE2_END:
		_stage = 3
		_action_row.visible = true
		_skip_btn.visible = false


func _input(event: InputEvent) -> void:
	if not _open or not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if ke.keycode == KEY_ESCAPE:
		_cancel_ceremony()
		get_viewport().set_input_as_handled()
	elif ke.keycode == KEY_SPACE and _stage < 3 and (_has_viewed_before or _reduced_motion):
		skip_animation()
		get_viewport().set_input_as_handled()


func _set_dim(val: float) -> void:
	var c: float = clampf(val, 0.0, 1.0)
	if _curtain != null:
		_curtain.color = Color(0.015, 0.022, 0.050, c * 0.72)
	if not is_equal_approx(c, _dim_sent):
		_dim_sent = c
		ceremony_dim_changed.emit(c)


func _populate_content(preview: Dictionary, comparison: Dictionary) -> void:
	var next_asc: int = maxi(1, int(preview.get("next_ascension_num", 1)))
	var permits_gain: int = maxi(1, int(preview.get("permits_gain", 1)))
	var start_scr: float = float(preview.get("starting_scrap", 200.0))
	var rookies: int = int(preview.get("starting_rookies", 1))
	var blitz: float = float(preview.get("veteran_blitz_mult", 1.35))
	_title_lbl.text = "★ ASCENSION #%d CEREMONY ★" % next_asc
	_sub_lbl.text = "STADIUM LIGHTS DIM · CROWD RISES · +%d DEMOLITION PERMITS" % permits_gain
	_gain_lbl.text = "RUN %d POWER: +%s START SCRAP · %d STARTER CREW · %.2fx VETERAN BLITZ" % [
		next_asc + 1, BigNumScript.fmt(start_scr), rookies, blitz
	]

	var has_prev: bool = bool(comparison.get("has_previous", false))
	var cur: Dictionary = comparison.get("current", {}) as Dictionary
	var prev: Dictionary = comparison.get("previous", {}) as Dictionary
	_first_run_lbl.visible = not has_prev

	var metrics: Array = [
		["COMPLETION TIME", float(prev.get("clear_sec", 0.0)), float(cur.get("clear_sec", 0.0)), true],
		["BUILDINGS DESTROYED", float(prev.get("buildings", 0)), float(cur.get("buildings", 0)), false],
		["LARGEST COLLAPSE", float(prev.get("max_collapse", 0)), float(cur.get("max_collapse", 0)), false],
		["PEAK PRODUCTION", float(prev.get("peak_sps", 0.0)), float(cur.get("peak_sps", 0.0)), false],
	]
	for i: int in range(mini(_comp_rows.size(), metrics.size())):
		var m: Array = metrics[i]
		var row: Dictionary = _comp_rows[i]
		var prev_v: float = float(m[1])
		var cur_v: float = float(m[2])
		var lower_better: bool = bool(m[3])
		(row["metric"] as Label).text = str(m[0])
		(row["prev"] as Label).text = _fmt_metric(i, prev_v) if has_prev else "—"
		(row["cur"] as Label).text = _fmt_metric(i, cur_v)
		var dlbl: Label = row["delta"]
		if not has_prev or prev_v <= 0.001:
			dlbl.text = "BENCHMARK"
			dlbl.add_theme_color_override("font_color", COL_GOLD)
		else:
			var pct: float = ((prev_v - cur_v) / prev_v) * 100.0 if lower_better else ((cur_v - prev_v) / prev_v) * 100.0
			dlbl.text = "%+.1f%%" % pct
			dlbl.add_theme_color_override("font_color", COL_GREEN if pct >= 0.0 else COL_MUTED)


static func _fmt_metric(idx: int, v: float) -> String:
	if idx == 0:
		return BigNumScript.fmt_duration(v)
	if idx == 3:
		return "%s/s" % BigNumScript.fmt(v)
	return BigNumScript.fmt(v)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "AscensionCeremonyRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	_curtain = ColorRect.new()
	_curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_curtain.color = Color(0.015, 0.022, 0.050, 0.0)
	_root.add_child(_curtain)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(760, 0)
	_panel.add_theme_stylebox_override("panel", Club.box(Club.NAVY, COL_GOLD, 18, 16, 2))
	center.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_panel.add_child(v)

	_title_lbl = Club.label("★ ASCENSION CEREMONY ★", 24, COL_GOLD)
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_title_lbl)

	_sub_lbl = Club.label("STADIUM LIGHTS DIM · CROWD RISES", 13, COL_CYAN)
	_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_sub_lbl)

	_comp_box = VBoxContainer.new()
	_comp_box.add_theme_constant_override("separation", 6)
	v.add_child(_comp_box)

	_first_run_lbl = Club.label("FIRST ASCENSION — RECORDING YOUR BENCHMARK RUN!", 12, COL_GOLD)
	_first_run_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_comp_box.add_child(_first_run_lbl)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	_comp_box.add_child(hdr)
	for col_t: Array in [["METRIC", 220], ["PREVIOUS RUN", 150], ["CURRENT RUN", 150], ["DELTA", 120]]:
		var hl := Club.label(str(col_t[0]), 11, COL_MUTED)
		hl.custom_minimum_size = Vector2(int(col_t[1]), 0)
		hdr.add_child(hl)

	_comp_rows.clear()
	for _i: int in range(4):
		var rp := PanelContainer.new()
		rp.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 8, 5, 1))
		_comp_box.add_child(rp)
		var rh := HBoxContainer.new()
		rh.add_theme_constant_override("separation", 10)
		rp.add_child(rh)
		var m_lbl := Club.label("", 12, Club.PAPER); m_lbl.custom_minimum_size = Vector2(220, 0); rh.add_child(m_lbl)
		var p_lbl := Club.label("", 12, COL_MUTED); p_lbl.custom_minimum_size = Vector2(150, 0); rh.add_child(p_lbl)
		var c_lbl := Club.label("", 13, COL_CYAN); c_lbl.custom_minimum_size = Vector2(150, 0); rh.add_child(c_lbl)
		var d_lbl := Club.label("", 12, COL_GREEN); d_lbl.custom_minimum_size = Vector2(120, 0); rh.add_child(d_lbl)
		_comp_rows.append({"metric": m_lbl, "prev": p_lbl, "cur": c_lbl, "delta": d_lbl})

	_gain_lbl = Club.label("", 12, COL_GOLD)
	_gain_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_comp_box.add_child(_gain_lbl)

	_skip_btn = Club.button("SKIP [SPACE]", Vector2(140, 30), 12)
	_skip_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.pressed.connect(skip_animation)
	v.add_child(_skip_btn)

	_action_row = HBoxContainer.new()
	_action_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_action_row.add_theme_constant_override("separation", 14)
	v.add_child(_action_row)

	var cancel_btn := Club.button("CANCEL [ESC]", Vector2(148, 38), 13)
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.pressed.connect(_cancel_ceremony)
	_action_row.add_child(cancel_btn)

	_confirm_btn = Club.button("TAKE THE FINAL SWING (ASCEND!)", Vector2(300, 38), 14, true)
	_confirm_btn.focus_mode = Control.FOCUS_NONE
	_confirm_btn.pressed.connect(confirm_ascension)
	_action_row.add_child(_confirm_btn)
