class_name ForemanReport
extends CanvasLayer

## Non-pausing Foreman's Office Demolition Analytics overlay (F2 / HUD Report button).
## Shows live Scrap/s, Scrap/min, Best Peak Scrap/s, Avg Clear Time, 4-Bucket Production
## Breakdown bars, Next Ascension ETA, and Stage Personal Records. Legible at 1280x800;
## zero per-frame Resource or Node allocations.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const UpgradePreviewScript := preload("res://scripts/incremental/upgrade_preview.gd")
const BossStageBuilderScript := preload("res://scripts/levels/boss_stage_builder.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

signal closed

const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_ORANGE := Color(1.0, 0.52, 0.20, 1.0)
const COL_MAGENTA := Color(1.0, 0.34, 0.80, 1.0)
const BAR_WIDTH: float = 210.0
const MAX_STAGE_ROWS: int = 8

const BUCKET_COLORS: Dictionary = {
	"crew": Color(0.28, 0.95, 0.56, 1.0),
	"manual": Color(1.0, 0.82, 0.24, 1.0),
	"elemental": Color(0.22, 0.92, 1.0, 1.0),
	"contracts": Color(1.0, 0.42, 0.82, 1.0),
}

var _open: bool = false
var _last_econ: EconomyStateScript = null
var _last_away_report: Dictionary = {}
var _refresh_accum: float = 0.0

var _root: Control
var _panel: PanelContainer
var _away_panel: PanelContainer
var _away_summary_lbl: Label
var _away_detail_lbl: Label
var _sps_lbl: Label
var _spm_lbl: Label
var _peak_lbl: Label
var _avg_lbl: Label

var _bucket_rows: Dictionary = {} # id -> {"fill": ColorRect, "val": Label, "pct": Label}
var _asc_eta_lbl: Label
var _asc_rem_lbl: Label
var _asc_bar_fill: ColorRect
var _stage_rows: Array[Dictionary] = []
var _boss_rows: Array[Dictionary] = []
var _empty_rec_lbl: Label


func _ready() -> void:
	layer = 16
	_build_ui()
	_root.visible = false


func _process(delta: float) -> void:
	if not _open or _last_econ == null:
		return
	_refresh_accum += delta
	if _refresh_accum >= 0.25:
		_refresh_accum = 0.0
		refresh(_last_econ)


func is_open() -> bool:
	return _open


func set_away_report(report: Dictionary) -> void:
	_last_away_report = report.duplicate(true) if report != null else {}
	_refresh_away_section()


func toggle(econ: EconomyStateScript = null, away_report: Dictionary = {}) -> void:
	if _open:
		close_report()
	else:
		open_report(econ, away_report)


func open_report(econ: EconomyStateScript = null, away_report: Dictionary = {}) -> void:
	_open = true
	if econ != null:
		_last_econ = econ
	if not away_report.is_empty():
		_last_away_report = away_report.duplicate(true)
	if _root != null:
		_root.visible = true
	_refresh_accum = 0.0
	_refresh_away_section()
	if _last_econ != null:
		refresh(_last_econ)


func close_report() -> void:
	if not _open:
		return
	_open = false
	if _root != null:
		_root.visible = false
	closed.emit()


func refresh(econ: EconomyStateScript) -> void:
	if econ == null or _panel == null:
		return
	_last_econ = econ
	var rep: Dictionary = econ.ledger.get_production_report()
	var sps: float = float(rep.get("scrap_per_sec", 0.0))
	var spm: float = float(rep.get("scrap_per_min", sps * 60.0))
	var peak: float = float(rep.get("best_scrap_per_sec", 0.0))

	_sps_lbl.text = BigNumScript.fmt_rate(sps)
	_spm_lbl.text = "%s/min" % BigNumScript.fmt(spm)
	_peak_lbl.text = BigNumScript.fmt_rate(peak)
	_avg_lbl.text = _fmt_sec(econ.avg_clear_sec) if econ.total_clears_timed > 0 else "--"

	# 4-Bucket Breakdown bars
	var breakdown: Array = rep.get("breakdown", [])
	for item: Variant in breakdown:
		if not (item is Dictionary):
			continue
		var d: Dictionary = item as Dictionary
		var bid: String = str(d.get("id", ""))
		if not _bucket_rows.has(bid):
			continue
		var row: Dictionary = _bucket_rows[bid]
		var pct: float = clampf(float(d.get("pct", 0.0)), 0.0, 100.0)
		var rate: float = float(d.get("rate", 0.0))
		(row["fill"] as ColorRect).size.x = BAR_WIDTH * (pct * 0.01)
		(row["val"] as Label).text = BigNumScript.fmt_rate(rate)
		(row["pct"] as Label).text = "%d%%" % int(round(pct))

	# Next Ascension ETA
	var eta_info: Dictionary = UpgradePreviewScript.estimate_time_to_next_ascension(econ, sps)
	var pending: int = int(eta_info.get("pending_permits", 0))
	var rem_scrap: float = float(eta_info.get("remaining_scrap", 0.0))
	var ratio: float = clampf(float(eta_info.get("progress_ratio", 0.0)), 0.0, 1.0)
	var eta_sec: float = float(eta_info.get("eta_sec", -1.0))
	var target_idx: int = int(eta_info.get("target_permit_index", 1))
	_asc_bar_fill.size.x = 496.0 * ratio
	if pending > 0:
		_asc_eta_lbl.text = "ASCENSION READY (+%d PERMIT%s)  ·  NEXT #%d ETA: %s" % [
			pending, "S" if pending > 1 else "", target_idx, _fmt_eta(eta_sec)
		]
		_asc_eta_lbl.add_theme_color_override("font_color", COL_GOLD)
	else:
		_asc_eta_lbl.text = "PERMIT #%d ETA: %s" % [target_idx, _fmt_eta(eta_sec)]
		_asc_eta_lbl.add_theme_color_override("font_color", COL_CYAN)
	_asc_rem_lbl.text = "%s remaining  (%d%%)" % [BigNumScript.fmt(rem_scrap), int(round(ratio * 100.0))]

	# Stage Personal Records (sorted by stage index)
	var stage_keys: Array[int] = []
	for k: Variant in econ.stage_records.keys():
		stage_keys.append(int(str(k)))
	stage_keys.sort()

	_empty_rec_lbl.visible = stage_keys.is_empty()
	for i: int in range(MAX_STAGE_ROWS):
		var row: Dictionary = _stage_rows[i]
		var box: Control = row["box"]
		if i < stage_keys.size():
			var s_idx: int = stage_keys[i]
			var rec: Dictionary = econ.stage_records.get(str(s_idx), {}) as Dictionary
			var best_s: float = float(rec.get("best_sec", 0.0))
			var clears: int = int(rec.get("clears", 0))
			box.visible = true
			(row["stage"] as Label).text = "Stage %d" % (s_idx + 1)
			(row["time"] as Label).text = "%s  (%dx)" % [_fmt_sec(best_s), clears]
		else:
			box.visible = false


	_refresh_boss_records(econ)


func _refresh_boss_records(econ: EconomyStateScript) -> void:
	for row: Dictionary in _boss_rows:
		var bid: String = str(row["id"])
		var info: Dictionary = BossStageBuilderScript.get_boss_info(bid)
		var defeated: bool = econ.is_boss_defeated(bid)
		var rec: Dictionary = econ.boss_records.get(bid, {}) as Dictionary
		var status_l: Label = row["status"]
		var bonus_l: Label = row["bonus"]
		if defeated:
			var best_s: float = float(rec.get("best_sec", 0.0))
			var cnt: int = maxi(1, int(rec.get("defeats", 1)))
			status_l.text = "%s (%dx)" % [_fmt_sec(best_s), cnt] if best_s > 0.0 else "Defeated (%dx)" % cnt
			status_l.add_theme_color_override("font_color", COL_GREEN)
			bonus_l.text = "★ %s" % str(info.get("unlock_desc", ""))
			bonus_l.add_theme_color_override("font_color", COL_GOLD)
		else:
			status_l.text = "Stage %d · Locked" % int(info.get("stage_milestone", 10))
			status_l.add_theme_color_override("font_color", Club.MUTED)
			bonus_l.text = str(info.get("unlock_desc", ""))
			bonus_l.add_theme_color_override("font_color", Color(0.50, 0.58, 0.70, 0.85))


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "ForemanReportRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(560, 0)
	_panel.add_theme_stylebox_override("panel", Club.box(Club.NAVY, Club.GOLD, 18, 14, 2))
	center.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_panel.add_child(v)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	v.add_child(hdr)
	var icon := TextureRect.new()
	icon.texture = IconFactoryScript.get_icon("scrap")
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(26, 26)
	hdr.add_child(icon)
	var title := Club.label("FOREMAN'S OFFICE · DEMOLITION REPORT", 19, Club.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)
	var close_btn := Club.button("Close [F4]", Vector2(104, 32), 13)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(close_report)
	hdr.add_child(close_btn)

	# Section 0: While You Were Gone (F1 Visible Idle Demolition)
	_away_panel = PanelContainer.new()
	_away_panel.add_theme_stylebox_override("panel", Club.box(Color(0.06, 0.16, 0.11, 0.94), Club.GOLD, 12, 8, 1))
	_away_panel.visible = false
	v.add_child(_away_panel)
	var aw_v := VBoxContainer.new()
	aw_v.add_theme_constant_override("separation", 2)
	_away_panel.add_child(aw_v)
	aw_v.add_child(Club.label("WHILE YOU WERE GONE", 11, Club.GOLD))
	_away_summary_lbl = Club.label("0 stages cleared · +0 Scrap", 14, COL_GREEN)
	aw_v.add_child(_away_summary_lbl)
	_away_detail_lbl = Club.label("", 11, Club.MUTED)
	aw_v.add_child(_away_detail_lbl)

	# Section 1: KPI Strip
	var kpi_grid := GridContainer.new()
	kpi_grid.columns = 4
	kpi_grid.add_theme_constant_override("h_separation", 8)
	v.add_child(kpi_grid)
	_sps_lbl = _make_kpi(kpi_grid, "LIVE SCRAP/S", "+0/s", COL_GREEN)
	_spm_lbl = _make_kpi(kpi_grid, "SCRAP / MIN", "0/min", COL_GOLD)
	_peak_lbl = _make_kpi(kpi_grid, "PEAK SCRAP/S", "+0/s", COL_CYAN)
	_avg_lbl = _make_kpi(kpi_grid, "AVG CLEAR", "--", Club.PAPER)

	# Section 2: 4-Bucket Production Breakdown
	var brk_panel := PanelContainer.new()
	brk_panel.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 9, 1))
	v.add_child(brk_panel)
	var brk_v := VBoxContainer.new()
	brk_v.add_theme_constant_override("separation", 6)
	brk_panel.add_child(brk_v)
	brk_v.add_child(Club.label("PRODUCTION BREAKDOWN (60s ROLLING)", 12, Club.GOLD))

	var bucket_defs: Array = [
		["crew", "Automated Crew"],
		["manual", "Manual Swings"],
		["elemental", "Elemental Damage"],
		["contracts", "Demolition Contracts"],
	]
	for bdef: Variant in bucket_defs:
		var bid: String = str(bdef[0])
		var blbl: String = str(bdef[1])
		var col: Color = BUCKET_COLORS.get(bid, COL_CYAN)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		brk_v.add_child(row)
		var name_l := Club.label(blbl, 13, Club.PAPER)
		name_l.custom_minimum_size = Vector2(150, 0)
		row.add_child(name_l)
		var bg := ColorRect.new()
		bg.custom_minimum_size = Vector2(BAR_WIDTH, 12)
		bg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bg.color = Color(0.06, 0.09, 0.16, 0.92)
		row.add_child(bg)
		var fill := ColorRect.new()
		fill.size = Vector2(0, 12)
		fill.color = col
		bg.add_child(fill)
		var val_l := Club.label("+0/s", 12, col)
		val_l.custom_minimum_size = Vector2(82, 0)
		val_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(val_l)
		var pct_l := Club.label("0%", 12, Club.MUTED)
		pct_l.custom_minimum_size = Vector2(40, 0)
		pct_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(pct_l)
		_bucket_rows[bid] = {"fill": fill, "val": val_l, "pct": pct_l}

	# Section 3: Next Ascension ETA
	var asc_panel := PanelContainer.new()
	asc_panel.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 9, 1))
	v.add_child(asc_panel)
	var asc_v := VBoxContainer.new()
	asc_v.add_theme_constant_override("separation", 4)
	asc_panel.add_child(asc_v)
	var asc_top := HBoxContainer.new()
	asc_v.add_child(asc_top)
	_asc_eta_lbl = Club.label("PERMIT #1 ETA: --", 13, COL_CYAN)
	_asc_eta_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	asc_top.add_child(_asc_eta_lbl)
	_asc_rem_lbl = Club.label("100M remaining (0%)", 12, Club.MUTED)
	asc_top.add_child(_asc_rem_lbl)
	var asc_bg := ColorRect.new()
	asc_bg.custom_minimum_size = Vector2(496, 8)
	asc_bg.color = Color(0.06, 0.09, 0.16, 0.92)
	asc_v.add_child(asc_bg)
	_asc_bar_fill = ColorRect.new()
	_asc_bar_fill.size = Vector2(0, 8)
	_asc_bar_fill.color = COL_GOLD
	asc_bg.add_child(_asc_bar_fill)

	_build_stage_records_section(v)
	_build_boss_records_section(v)
	_refresh_away_section()


func _build_stage_records_section(v: VBoxContainer) -> void:
	var rec_panel := PanelContainer.new()
	rec_panel.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 9, 1))
	v.add_child(rec_panel)
	var rec_v := VBoxContainer.new()
	rec_v.add_theme_constant_override("separation", 5)
	rec_panel.add_child(rec_v)
	rec_v.add_child(Club.label("STAGE PERSONAL RECORDS", 12, Club.GOLD))
	_empty_rec_lbl = Club.label("Clear any stage to record your fastest demolition times!", 12, Club.MUTED)
	rec_v.add_child(_empty_rec_lbl)

	var rec_grid := GridContainer.new()
	rec_grid.columns = 2
	rec_grid.add_theme_constant_override("h_separation", 16)
	rec_grid.add_theme_constant_override("v_separation", 4)
	rec_v.add_child(rec_grid)
	_stage_rows.clear()
	for _i: int in range(MAX_STAGE_ROWS):
		var hb := HBoxContainer.new()
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.visible = false
		rec_grid.add_child(hb)
		var sl := Club.label("Stage 1", 12, Club.PAPER)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(sl)
		var tl := Club.label("0:00 (0x)", 12, COL_CYAN)
		hb.add_child(tl)
		_stage_rows.append({"box": hb, "stage": sl, "time": tl})


func _build_boss_records_section(v: VBoxContainer) -> void:
	var b_panel := PanelContainer.new()
	b_panel.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 8, 1))
	v.add_child(b_panel)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 3)
	b_panel.add_child(bv)
	bv.add_child(Club.label("BOSS RECORDS & PERMANENT UNLOCKS", 12, Club.GOLD))
	_boss_rows.clear()
	for bid: String in BossStageBuilderScript.BOSS_ORDER:
		var info: Dictionary = BossStageBuilderScript.get_boss_info(bid)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		bv.add_child(row)
		var name_l := Club.label(str(info.get("name", bid)), 11, Club.PAPER)
		name_l.custom_minimum_size = Vector2(162, 0)
		row.add_child(name_l)
		var status_l := Club.label("Locked", 11, Club.MUTED)
		status_l.custom_minimum_size = Vector2(118, 0)
		row.add_child(status_l)
		var bonus_l := Club.label(str(info.get("unlock_desc", "")), 11, Club.MUTED)
		bonus_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bonus_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(bonus_l)
		_boss_rows.append({"id": bid, "status": status_l, "bonus": bonus_l})


func _refresh_away_section() -> void:
	if _away_panel == null:
		return
	var total_s: float = float(_last_away_report.get("total_scrap", 0.0))
	var stages: int = int(_last_away_report.get("stages_cleared", 0))
	var vox: int = int(_last_away_report.get("voxels_flattened", 0))
	if total_s <= 0.0 and stages <= 0:
		_away_panel.visible = false
		return
	_away_panel.visible = true
	var summary: String = str(_last_away_report.get("summary_line", ""))
	if summary.is_empty():
		summary = "%d stages cleared · +%s Scrap" % [stages, BigNumScript.fmt(total_s)]
	_away_summary_lbl.text = summary
	var away_s: float = float(_last_away_report.get("elapsed_sec", 0.0))
	var crew_s: float = float(_last_away_report.get("crew_scrap", 0.0))
	var can_s: float = float(_last_away_report.get("cannon_scrap", 0.0))
	var drn_s: float = float(_last_away_report.get("drone_scrap", 0.0))
	_away_detail_lbl.text = "Away %s · %s voxels flattened · Crew +%s · Cannons +%s · Drones +%s" % [
		BigNumScript.fmt_duration(away_s),
		BigNumScript.fmt(float(vox)),
		BigNumScript.fmt(crew_s),
		BigNumScript.fmt(can_s),
		BigNumScript.fmt(drn_s),
	]


func _make_kpi(grid: GridContainer, title: String, init_val: String, col: Color) -> Label:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 8, 6, 1))
	grid.add_child(p)
	var kv := VBoxContainer.new()
	kv.add_theme_constant_override("separation", 2)
	p.add_child(kv)
	kv.add_child(Club.label(title, 10, Club.MUTED))
	var vl := Club.label(init_val, 15, col)
	kv.add_child(vl)
	return vl


static func _fmt_sec(sec: float) -> String:
	var s: float = maxf(0.0, sec)
	if s < 60.0:
		return "%.1fs" % s
	var mins: int = int(s) / 60
	var rem: float = s - float(mins * 60)
	return "%dm %04.1fs" % [mins, rem]


static func _fmt_eta(sec: float) -> String:
	if sec < 0.0 or is_nan(sec) or is_inf(sec):
		return "--"
	if sec <= 0.5:
		return "NOW!"
	if sec > 86400.0 * 7.0:
		return ">7d"
	return BigNumScript.fmt_duration(sec)
