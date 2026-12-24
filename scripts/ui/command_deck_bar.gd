class_name CommandDeckBar
extends CanvasLayer

## Unified Top Navigation Strip for all 6 non-pausing overlay panels:
## SHOP [Tab] | STATS [F4] | EVOLVE [F7] | PRESTIGE [F8] | MUSEUM [F9] | TRIALS [F10]
## Shown whenever any panel is open; supports mouse clicks & Gamepad LB/RB tab cycling
## with gentle progressive disclosure hints. Crisp at 1280x800; every fn <= 150 lines.

const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const InputGlyphsScript := preload("res://scripts/ui/input_glyphs.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

signal panel_selected(panel_id: String)

const PANEL_ORDER: PackedStringArray = ["shop", "foreman", "evolve", "prestige", "museum", "trials"]
const PANEL_LABELS: Dictionary = {
	"shop": "SHOP [Tab]",
	"foreman": "STATS [F4]",
	"evolve": "EVOLVE [F7]",
	"prestige": "PRESTIGE [F8]",
	"museum": "MUSEUM [F9]",
	"trials": "TRIALS [F10]",
}

var _active_panel: String = ""
var _input_device: int = InputGlyphsScript.Device.KBM
var _root: Control
var _panel: PanelContainer
var _lb_lbl: Label
var _rb_lbl: Label
var _btns: Dictionary = {} # panel_id -> Button
var _sb_on: StyleBoxFlat
var _sb_off: StyleBoxFlat
var _sb_dim: StyleBoxFlat


func _ready() -> void:
	layer = 20
	_sb_on = Club.box(Color(0.14, 0.28, 0.44, 0.98), Club.GOLD, 12, 5, 2)
	_sb_off = Club.box(Club.NAVY, Club.LINE, 12, 5, 1)
	_sb_dim = Club.box(Color(0.05, 0.08, 0.14, 0.86), Color(0.22, 0.28, 0.40, 0.65), 12, 5, 1)
	_build_ui()
	_root.visible = false


func is_visible_deck() -> bool:
	return _root != null and _root.visible


func get_active_panel() -> String:
	return _active_panel


func set_input_device(device: int) -> void:
	if _input_device == device:
		return
	_input_device = device
	if _lb_lbl != null and _rb_lbl != null:
		var hints: PackedStringArray = InputGlyphsScript.get_deck_cycle_hints(_input_device)
		_lb_lbl.text = hints[0]
		_rb_lbl.text = hints[1]
	if _btns.has("shop"):
		(_btns["shop"] as Button).text = "SHOP [%s]" % InputGlyphsScript.get_prompt("toggle_shop", _input_device)


func cycle_panel(dir: int) -> String:
	var idx: int = PANEL_ORDER.find(_active_panel)
	if idx < 0:
		idx = 0
	var next_id: String = PANEL_ORDER[posmod(idx + dir, PANEL_ORDER.size())]
	panel_selected.emit(next_id)
	return next_id


func sync_state(active_panel_id: String, econ: EconomyStateScript = null) -> void:
	_active_panel = active_panel_id
	if _root == null:
		return
	var show_deck: bool = not _active_panel.is_empty()
	_root.visible = show_deck
	if not show_deck:
		return

	var evolve_ready: bool = true
	var prestige_ready: bool = true
	var museum_ready: bool = true
	var trials_ready: bool = true
	if econ != null:
		evolve_ready = (
			econ.highest_stage_cleared >= 1
			or econ.essence > 0.0
			or econ.core_shards > 0
			or not econ.evolutions_unlocked.is_empty()
		)
		prestige_ready = (
			econ.lifetime_scrap >= 50000000.0
			or econ.total_ascensions >= 1
			or econ.total_permits_earned > 0
		)
		museum_ready = (
			econ.highest_stage_cleared >= 1
			or not econ.equipment_owned.is_empty()
			or not econ.bosses_defeated.is_empty()
		)
		trials_ready = (econ.total_ascensions >= 1)

	for pid: String in PANEL_ORDER:
		var btn: Button = _btns[pid]
		var is_on: bool = (pid == _active_panel)
		var unlocked: bool = true
		var hint: String = ""
		if pid == "evolve" and not evolve_ready:
			unlocked = false
			hint = "Clear Stage 1 or earn Essence/Shards to unlock Evolutions"
		elif pid == "prestige" and not prestige_ready:
			unlocked = false
			hint = "Reach 50M Scrap or Ascend 1x to unlock Prestige & Auto-Foreman"
		elif pid == "museum" and not museum_ready:
			unlocked = false
			hint = "Clear Stage 1 or earn 1st Boss Trophy / Gear"
		elif pid == "trials" and not trials_ready:
			unlocked = false
			hint = "Ascend 1x to unlock Mastery Trials (3D Clubhouse open anytime)"

		btn.tooltip_text = hint
		if is_on:
			btn.add_theme_stylebox_override("normal", _sb_on)
			btn.add_theme_color_override("font_color", Club.GOLD)
		elif unlocked:
			btn.add_theme_stylebox_override("normal", _sb_off)
			btn.add_theme_color_override("font_color", Club.PAPER)
		else:
			btn.add_theme_stylebox_override("normal", _sb_dim)
			btn.add_theme_color_override("font_color", Color(0.50, 0.58, 0.72, 0.82))


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "CommandDeckRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var wrap := CenterContainer.new()
	wrap.anchor_left = 0.0
	wrap.anchor_right = 1.0
	wrap.anchor_top = 0.0
	wrap.anchor_bottom = 0.0
	wrap.offset_top = 8
	wrap.offset_bottom = 48
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(wrap)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", Club.box(Color(0.035, 0.055, 0.11, 0.96), Club.GOLD, 10, 4, 2))
	wrap.add_child(_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_panel.add_child(row)

	_lb_lbl = Club.label("[LB]", 11, Club.MUTED)
	_lb_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_lb_lbl)

	_btns.clear()
	for pid: String in PANEL_ORDER:
		var b := Button.new()
		b.text = str(PANEL_LABELS.get(pid, pid.to_upper()))
		b.custom_minimum_size = Vector2(106, 28)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 11)
		b.add_theme_color_override("font_color", Club.PAPER)
		b.add_theme_stylebox_override("normal", _sb_off)
		b.add_theme_stylebox_override("hover", _sb_on)
		b.pressed.connect(func() -> void: panel_selected.emit(pid))
		row.add_child(b)
		_btns[pid] = b

	_rb_lbl = Club.label("[RB]", 11, Club.MUTED)
	_rb_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_rb_lbl)
