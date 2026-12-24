class_name StageEditorUi
extends CanvasLayer

## Milestone 13: In-Game 3D Voxel Stage Editor HUD Dock (1280x800 safe, layer = 17).
## Displays 10 semantic MagicaVoxel material tag buttons, 4 brushes (Single/3x3/Box/Erase),
## X-Mirror symmetry toggle, Undo/Redo, Starter/Clear, TEST STAGE, SAVE .VOX, WORKSHOP & EXIT.
## Pure UI presentation emitting typed signals to PanelDeckCoordinator / MainController.

const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

signal brush_selected(brush_id: int)
signal material_selected(palette_idx: int)
signal mirror_toggled(enabled: bool)
signal undo_requested
signal redo_requested
signal starter_requested
signal clear_requested
signal test_stage_requested
signal save_vox_requested(stage_name: String)
signal workshop_requested
signal exit_requested

const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_MUTED := Color(0.66, 0.76, 0.88, 1.0)

const BRUSH_NAMES: PackedStringArray = ["SINGLE", "3x3 CUBE", "BOX FILL", "ERASE"]

var _open: bool = false
var _active_brush: int = 0
var _active_palette_idx: int = 1
var _mirror_on: bool = true

var _root: Control
var _top_panel: PanelContainer
var _left_panel: PanelContainer
var _stats_lbl: Label
var _status_lbl: Label
var _name_edit: LineEdit
var _mirror_btn: Button
var _brush_btns: Array[Button] = []
var _mat_btns: Dictionary = {} # palette_idx -> Button

var _sb_on: StyleBoxFlat
var _sb_off: StyleBoxFlat
var _sb_action: StyleBoxFlat


func _ready() -> void:
	layer = 17
	_sb_on = Club.box(Color(0.14, 0.28, 0.44, 0.98), COL_GOLD, 8, 4, 2)
	_sb_off = Club.box(Club.NAVY, Club.LINE, 8, 4, 1)
	_sb_action = Club.box(Color(0.08, 0.30, 0.20, 0.98), COL_GREEN, 8, 4, 2)
	_build_ui()
	_root.visible = false


func is_open() -> bool:
	return _open


func open_editor(stats: Dictionary = {}) -> void:
	_open = true
	if _root != null:
		_root.visible = true
	sync_stats(stats)


func close_editor() -> void:
	_open = false
	if _root != null:
		_root.visible = false


func set_status(ok: bool, msg: String) -> void:
	if _status_lbl == null:
		return
	_status_lbl.text = msg
	_status_lbl.add_theme_color_override("font_color", COL_GREEN if ok else Color(1.0, 0.42, 0.34))


func sync_stats(stats: Dictionary) -> void:
	if stats.is_empty():
		return
	_active_brush = int(stats.get("brush", _active_brush))
	_active_palette_idx = int(stats.get("palette_idx", _active_palette_idx))
	_mirror_on = bool(stats.get("x_mirror", _mirror_on))
	if _stats_lbl != null:
		_stats_lbl.text = "VOXELS: %d  ·  CORES: %d  ·  UNDO: %d  ·  LMB Paint  ·  RMB Orbit  ·  Wheel Zoom" % [
			int(stats.get("voxel_count", 0)),
			int(stats.get("core_count", 0)),
			int(stats.get("undo_depth", 0)),
		]
	_refresh_button_states()


func _refresh_button_states() -> void:
	for i: int in range(_brush_btns.size()):
		var on: bool = (i == _active_brush)
		_brush_btns[i].add_theme_stylebox_override("normal", _sb_on if on else _sb_off)
		_brush_btns[i].add_theme_color_override("font_color", COL_GOLD if on else Club.PAPER)
	for pidx: int in _mat_btns.keys():
		var b: Button = _mat_btns[pidx]
		var on: bool = (pidx == _active_palette_idx)
		b.add_theme_stylebox_override("normal", _sb_on if on else _sb_off)
		b.add_theme_color_override("font_color", COL_GOLD if on else Club.PAPER)
	if _mirror_btn != null:
		_mirror_btn.text = "X-MIRROR: ON" if _mirror_on else "X-MIRROR: OFF"
		_mirror_btn.add_theme_stylebox_override("normal", _sb_on if _mirror_on else _sb_off)
		_mirror_btn.add_theme_color_override("font_color", COL_GOLD if _mirror_on else COL_MUTED)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "StageEditorUiRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_top_toolbar()
	_build_left_palette_dock()
	_refresh_button_states()


func _build_top_toolbar() -> void:
	var wrap := MarginContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	wrap.add_theme_constant_override("margin_left", 14)
	wrap.add_theme_constant_override("margin_right", 14)
	wrap.add_theme_constant_override("margin_top", 10)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(wrap)

	_top_panel = PanelContainer.new()
	_top_panel.add_theme_stylebox_override("panel", Club.box(Club.NAVY, COL_GOLD, 12, 8, 2))
	wrap.add_child(_top_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_top_panel.add_child(v)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	v.add_child(row1)
	var title := Club.label(tr("UI_STAGE_EDITOR"), 15, COL_GOLD)
	row1.add_child(title)
	_name_edit = LineEdit.new()
	_name_edit.text = "my_custom_fortress"
	_name_edit.placeholder_text = "stage_filename"
	_name_edit.custom_minimum_size = Vector2(180, 28)
	row1.add_child(_name_edit)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(spacer)

	_add_action_btn(row1, "UNDO [Z]", Vector2(82, 28), _sb_off, func() -> void: undo_requested.emit())
	_add_action_btn(row1, "REDO [Y]", Vector2(82, 28), _sb_off, func() -> void: redo_requested.emit())
	_add_action_btn(row1, "STARTER", Vector2(78, 28), _sb_off, func() -> void: starter_requested.emit())
	_add_action_btn(row1, "CLEAR", Vector2(68, 28), _sb_off, func() -> void: clear_requested.emit())
	_add_action_btn(row1, "TEST STAGE", Vector2(104, 28), _sb_action, func() -> void: test_stage_requested.emit())
	_add_action_btn(row1, "SAVE .VOX", Vector2(94, 28), _sb_on, func() -> void: save_vox_requested.emit(_name_edit.text.strip_edges()))
	_add_action_btn(row1, "WORKSHOP", Vector2(94, 28), _sb_off, func() -> void: workshop_requested.emit())
	_add_action_btn(row1, "EXIT [Esc]", Vector2(88, 28), _sb_off, func() -> void: exit_requested.emit())

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	v.add_child(row2)
	_stats_lbl = Club.label("VOXELS: 0  ·  CORES: 0  ·  LMB Paint  ·  RMB Orbit", 11, COL_CYAN)
	row2.add_child(_stats_lbl)
	_status_lbl = Club.label("Paint at least 1 Core (#250) to make a playable stage!", 11, COL_MUTED)
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row2.add_child(_status_lbl)


func _build_left_palette_dock() -> void:
	var wrap := MarginContainer.new()
	wrap.anchor_left = 0.0
	wrap.anchor_right = 0.0
	wrap.anchor_top = 0.0
	wrap.anchor_bottom = 0.0
	wrap.offset_left = 14
	wrap.offset_top = 92
	wrap.offset_right = 278
	wrap.offset_bottom = 778
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(wrap)

	_left_panel = PanelContainer.new()
	_left_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_left_panel.add_theme_stylebox_override("panel", Club.box(Club.NAVY, Club.LINE, 10, 8, 2))
	wrap.add_child(_left_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	_left_panel.add_child(v)

	v.add_child(Club.label("BRUSH & SYMMETRY", 11, COL_GOLD))
	var bgrid := GridContainer.new()
	bgrid.columns = 2
	bgrid.add_theme_constant_override("h_separation", 4)
	bgrid.add_theme_constant_override("v_separation", 4)
	v.add_child(bgrid)
	_brush_btns.clear()
	for i: int in range(BRUSH_NAMES.size()):
		var b := _make_dock_btn(BRUSH_NAMES[i], func() -> void:
			_active_brush = i
			_refresh_button_states()
			brush_selected.emit(i)
		)
		bgrid.add_child(b)
		_brush_btns.append(b)

	_mirror_btn = _make_dock_btn("X-MIRROR: ON", func() -> void:
		_mirror_on = not _mirror_on
		_refresh_button_states()
		mirror_toggled.emit(_mirror_on)
	)
	v.add_child(_mirror_btn)

	v.add_child(Club.label("SEMANTIC MATERIAL TAGS (10)", 11, COL_GOLD))
	_mat_btns.clear()
	for entry: Dictionary in CustomStageLoaderScript.get_material_tag_legend():
		var pidx: int = int(entry.get("palette_index", 1))
		var tag: String = str(entry.get("tag", "Masonry"))
		var mb := _make_dock_btn("#%d  %s" % [pidx, tag], func() -> void:
			_active_palette_idx = pidx
			_refresh_button_states()
			material_selected.emit(pidx)
		)
		mb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		mb.custom_minimum_size = Vector2(236, 26)
		v.add_child(mb)
		_mat_btns[pidx] = mb


func _add_action_btn(parent: HBoxContainer, caption: String, min_sz: Vector2, sb: StyleBoxFlat, cb: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.custom_minimum_size = min_sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", sb)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _make_dock_btn(caption: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 26)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	b.add_theme_color_override("font_color", Club.PAPER)
	b.add_theme_stylebox_override("normal", _sb_off)
	b.pressed.connect(cb)
	return b
