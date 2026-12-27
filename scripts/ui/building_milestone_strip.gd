class_name BuildingMilestoneStrip
extends CanvasLayer

## Milestone 25B: Compact 5-Pip Building Sub-Milestone Strip & Celebration Toast.
## Docked upper-center below the Cores pill, automatically constrained left of the
## 420px Dugout sidebar when docked. Zero per-frame StyleBox or Node allocations.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")

const COL_BG := Color(0.042, 0.058, 0.112, 0.90)
const COL_BORDER := Color(0.24, 0.44, 0.68, 0.78)
const COL_GOLD := Color(1.0, 0.808, 0.341, 1.0)
const COL_INCOME := Color(0.282, 0.949, 0.561, 1.0)
const COL_INFO := Color(0.408, 0.784, 1.0, 1.0)
const COL_MUTED := Color(0.56, 0.66, 0.78, 0.88)
const COL_TEXT := Color(0.96, 0.97, 1.0, 1.0)

const TOAST_DURATION: float = 2.8

var _root: Control
var _strip_wrap: CenterContainer
var _strip_panel: PanelContainer
var _pip_lbls: Array[Label] = []
var _next_lbl: Label
var _toast_wrap: CenterContainer
var _toast_panel: PanelContainer
var _toast_title_lbl: Label
var _toast_reward_lbl: Label

var _completed_count: int = 0
var _last_mask: int = -1
var _last_next_idx: int = -2
var _last_toast_seq: int = 0
var _toast_timer: float = 0.0
var _toast_active: bool = false
var _last_dugout_docked: bool = false


func _ready() -> void:
	layer = 11
	_build_ui()


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if not _toast_active and _toast_wrap != null:
			_toast_wrap.visible = true
			_toast_active = true
		if _toast_panel != null:
			_toast_panel.modulate.a = 1.0 if _toast_timer > 0.5 else clampf(_toast_timer / 0.5, 0.0, 1.0)
	elif _toast_active:
		if _toast_wrap != null:
			_toast_wrap.visible = false
		_toast_active = false


func is_strip_visible() -> bool:
	return _strip_wrap != null and _strip_wrap.visible


func get_completed_count() -> int:
	return _completed_count


func get_next_label_text() -> String:
	return _next_lbl.text if _next_lbl != null else ""


func is_toast_active() -> bool:
	return _toast_active


func sync_from_sim(sim: GameSim, dugout_docked: bool, suppressed: bool = false) -> void:
	if _strip_wrap == null:
		return
	if dugout_docked != _last_dugout_docked:
		_last_dugout_docked = dugout_docked
		var right_off: float = -432.0 if dugout_docked else 0.0
		_strip_wrap.offset_right = right_off
		if _toast_wrap != null:
			_toast_wrap.offset_right = right_off

	var in_cage: bool = sim != null and sim.batting_cage != null and sim.batting_cage.active
	var hide_all: bool = suppressed or in_cage
	var valid_phase: bool = sim != null and (
		sim.phase == VoxelTypes.GamePhase.SERVE
		or sim.phase == VoxelTypes.GamePhase.PLAYING
		or sim.phase == VoxelTypes.GamePhase.EXPANDING
	)
	var has_sys: bool = valid_phase and sim._ingestor != null and sim._ingestor.demo_phases != null and sim._ingestor.demo_phases.milestones != null
	var show_strip: bool = has_sys and not hide_all
	if _strip_wrap.visible != show_strip:
		_strip_wrap.visible = show_strip
	if not show_strip:
		if hide_all and _toast_active:
			_toast_timer = 0.0
			_toast_active = false
			if _toast_wrap != null:
				_toast_wrap.visible = false
		return

	var snap: Dictionary = sim._ingestor.demo_phases.milestones.get_snapshot()
	var mask: int = int(snap.get("completed_mask", 0))
	var cnt: int = int(snap.get("completed_count", 0))
	var tot: int = maxi(1, int(snap.get("total", 5)))
	var next_idx: int = int(snap.get("next_index", -1))
	var next_title: String = str(snap.get("next_title", ""))
	_completed_count = cnt

	if mask != _last_mask or next_idx != _last_next_idx:
		_last_mask = mask
		_last_next_idx = next_idx
		var items_raw: Variant = snap.get("items", [])
		var items: Array = (items_raw as Array) if items_raw is Array else []
		for i: int in range(_pip_lbls.size()):
			var done: bool = (mask & (1 << i)) != 0
			var pip: Label = _pip_lbls[i]
			pip.text = "●" if done else "○"
			pip.add_theme_color_override("font_color", COL_GOLD if done else COL_MUTED)
			if i < items.size() and items[i] is Dictionary:
				pip.tooltip_text = str((items[i] as Dictionary).get("title", ""))
		if cnt >= tot or next_title.is_empty():
			_next_lbl.text = "BUILDING MILESTONES COMPLETE · %d/%d" % [cnt, tot]
			_next_lbl.add_theme_color_override("font_color", COL_GOLD)
		else:
			_next_lbl.text = "NEXT: %s · %d/%d" % [next_title.to_upper(), cnt, tot]
			_next_lbl.add_theme_color_override("font_color", COL_INFO)

	var seq: int = int(snap.get("last_reached_seq", 0))
	if seq < _last_toast_seq:
		_last_toast_seq = seq
	elif seq > _last_toast_seq:
		_last_toast_seq = seq
		var r_title: String = str(snap.get("last_reached_title", "MILESTONE")).to_upper()
		var r_scrap: float = float(snap.get("last_reached_reward", 0.0))
		_show_toast(r_title, r_scrap)


func _show_toast(title: String, reward_scrap: float) -> void:
	if _toast_wrap == null:
		return
	_toast_title_lbl.text = "★ %s" % title
	if reward_scrap > 0.0:
		_toast_reward_lbl.text = "+%s SCRAP" % BigNumScript.fmt(reward_scrap)
		_toast_reward_lbl.visible = true
	else:
		_toast_reward_lbl.visible = false
	_toast_timer = TOAST_DURATION
	_toast_panel.modulate.a = 1.0
	_toast_wrap.visible = true
	_toast_active = true


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "BuildingMilestoneRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_strip_wrap = CenterContainer.new()
	_strip_wrap.name = "BuildingMilestoneStripWrap"
	_strip_wrap.anchor_left = 0.0
	_strip_wrap.anchor_right = 1.0
	_strip_wrap.anchor_top = 0.0
	_strip_wrap.anchor_bottom = 0.0
	_strip_wrap.offset_top = 86
	_strip_wrap.offset_bottom = 114
	_strip_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip_wrap.visible = false
	_root.add_child(_strip_wrap)

	_strip_panel = PanelContainer.new()
	_strip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip_panel.add_theme_stylebox_override("panel", _make_style(COL_BG, COL_BORDER, 9, 1, 12, 3))
	_strip_wrap.add_child(_strip_panel)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip_panel.add_child(h)

	_pip_lbls.clear()
	for _i: int in range(5):
		var pl := Label.new()
		pl.text = "○"
		pl.add_theme_font_size_override("font_size", 12)
		pl.add_theme_color_override("font_color", COL_MUTED)
		pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(pl)
		_pip_lbls.append(pl)

	_next_lbl = Label.new()
	_next_lbl.text = "NEXT: BREACH THE EXTERIOR · 0/5"
	_next_lbl.add_theme_font_size_override("font_size", 11)
	_next_lbl.add_theme_color_override("font_color", COL_INFO)
	_next_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(_next_lbl)

	_toast_wrap = CenterContainer.new()
	_toast_wrap.name = "BuildingMilestoneToastWrap"
	_toast_wrap.anchor_left = 0.0
	_toast_wrap.anchor_right = 1.0
	_toast_wrap.anchor_top = 0.0
	_toast_wrap.anchor_bottom = 0.0
	_toast_wrap.offset_top = 118
	_toast_wrap.offset_bottom = 152
	_toast_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_wrap.visible = false
	_root.add_child(_toast_wrap)

	_toast_panel = PanelContainer.new()
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_theme_stylebox_override("panel", _make_style(Color(0.055, 0.095, 0.145, 0.95), COL_GOLD, 10, 2, 16, 5))
	_toast_wrap.add_child(_toast_panel)

	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 10)
	th.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_child(th)

	_toast_title_lbl = Label.new()
	_toast_title_lbl.text = "★ MILESTONE"
	_toast_title_lbl.add_theme_font_size_override("font_size", 13)
	_toast_title_lbl.add_theme_color_override("font_color", COL_GOLD)
	_toast_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	th.add_child(_toast_title_lbl)

	_toast_reward_lbl = Label.new()
	_toast_reward_lbl.text = "+0 SCRAP"
	_toast_reward_lbl.add_theme_font_size_override("font_size", 13)
	_toast_reward_lbl.add_theme_color_override("font_color", COL_INCOME)
	_toast_reward_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	th.add_child(_toast_reward_lbl)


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
