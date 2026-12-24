class_name TrialsPanel
extends CanvasLayer

## Non-pausing Milestone 12 Ascension Mastery Trials & 3D Clubhouse Hub overlay (F10).
## Lists all 5 Ascension Mastery Trials (unlocked at total_ascensions >= 1) with rule
## descriptions, permanent Perk Badge rewards, Start/Abandon controls, and a prominent
## 3D Clubhouse & Live DPS Training Dummy launcher. Crisp at 1280x800; every fn <= 150L.

const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

signal trial_start_requested(trial_id: String)
signal trial_exit_requested
signal clubhouse_3d_requested
signal closed

const TRIALS_DATA_PATH := "res://data/mastery_trials.json"
const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_MUTED := Color(0.65, 0.75, 0.88, 1.0)
const COL_LOCKED := Color(0.45, 0.52, 0.64, 0.9)

const FALLBACK_TRIALS: Array[Dictionary] = [
	{"id": "trial_lone_slugger", "name": "Lone Slugger", "rules_desc": "No Hired Crew — pure manual demolition.", "perk_desc": "+35% Permanent Manual Swing Damage"},
	{"id": "trial_one_ball", "name": "One-Ball Precision", "rules_desc": "Max 1 Ball active; 2x Combo growth.", "perk_desc": "+20% Permanent Sweet-Spot Scrap"},
	{"id": "trial_zero_g", "name": "Zero-G Pinball", "rules_desc": "0.55x Low Gravity + Ball Frenzy.", "perk_desc": "+15% Permanent Crater Radius"},
	{"id": "trial_blitz_90", "name": "90-Second Blitz", "rules_desc": "Clear 2 stages within 90 seconds.", "perk_desc": "+15% Permanent Demolition Permit Gain"},
	{"id": "trial_velocity_acoustics", "name": "Velocity & Acoustics", "rules_desc": "Speed-Armor & Resonance Crystal fortress.", "perk_desc": "+20% Permanent Elemental Reaction Power"},
]

var _open: bool = false
var _last_econ: EconomyStateScript = null
var _active_trial_id: String = ""
var _trial_defs: Array[Dictionary] = []

var _root: Control
var _panel: PanelContainer
var _status_lbl: Label
var _abandon_btn: Button
var _clubhouse_btn: Button
var _trial_rows: Dictionary = {} # trial_id -> {"badge_lbl": Label, "start_btn": Button}

var _sb_card: StyleBoxFlat
var _sb_card_done: StyleBoxFlat
var _sb_btn_start: StyleBoxFlat
var _sb_btn_done: StyleBoxFlat
var _sb_btn_locked: StyleBoxFlat


func _ready() -> void:
	layer = 16
	_trial_defs = _load_trial_defs()
	_build_styles()
	_build_ui()
	_root.visible = false


func is_open() -> bool:
	return _open


func toggle(econ: EconomyStateScript = null, active_trial_id: String = "") -> void:
	if _open:
		close_panel()
	else:
		open_panel(econ, active_trial_id)


func open_panel(econ: EconomyStateScript = null, active_trial_id: String = "") -> void:
	_open = true
	if econ != null:
		_last_econ = econ
	_active_trial_id = active_trial_id
	if _root != null:
		_root.visible = true
	if _last_econ != null:
		refresh(_last_econ, _active_trial_id)


func close_panel() -> void:
	if not _open:
		return
	_open = false
	if _root != null:
		_root.visible = false
	closed.emit()


func refresh(econ: EconomyStateScript, active_trial_id: String = "") -> void:
	if econ == null or _panel == null:
		return
	_last_econ = econ
	_active_trial_id = active_trial_id
	var unlocked: bool = econ.total_ascensions >= 1
	var done_cnt: int = econ.trials_completed.size()
	if not _active_trial_id.is_empty():
		_status_lbl.text = "ACTIVE TRIAL: %s  ·  COMPLETE TO EARN PERMANENT PERK BADGE (%d/5 DONE)" % [_active_trial_id.to_upper(), done_cnt]
		_status_lbl.add_theme_color_override("font_color", COL_GOLD)
	elif unlocked:
		_status_lbl.text = "MASTERY TRIALS UNLOCKED (%d / 5 MASTERED)  ·  TEMPORARY MODE — CAREER SAFE" % done_cnt
		_status_lbl.add_theme_color_override("font_color", COL_CYAN)
	else:
		_status_lbl.text = "ASCEND 1x TO UNLOCK MASTERY TRIALS  ·  3D CLUBHOUSE & DPS DUMMY OPEN ANYTIME!"
		_status_lbl.add_theme_color_override("font_color", COL_MUTED)

	if _abandon_btn != null:
		_abandon_btn.visible = not _active_trial_id.is_empty()

	for spec: Dictionary in _trial_defs:
		var tid: String = str(spec.get("id", ""))
		if not _trial_rows.has(tid):
			continue
		var ref: Dictionary = _trial_rows[tid]
		var card: PanelContainer = ref["card"]
		var badge: Label = ref["badge_lbl"]
		var btn: Button = ref["start_btn"]
		var is_done: bool = econ.is_trial_completed(tid)
		var is_active: bool = (tid == _active_trial_id)
		card.add_theme_stylebox_override("panel", _sb_card_done if is_done else _sb_card)
		if is_active:
			badge.text = "IN PROGRESS"
			badge.add_theme_color_override("font_color", COL_GOLD)
			btn.text = "RUNNING..."
			btn.disabled = true
			btn.add_theme_stylebox_override("normal", _sb_btn_done)
			btn.add_theme_stylebox_override("disabled", _sb_btn_done)
		elif is_done:
			badge.text = "★ MASTERED"
			badge.add_theme_color_override("font_color", COL_GOLD)
			btn.text = "REPLAY TRIAL"
			btn.disabled = not unlocked
			btn.add_theme_stylebox_override("normal", _sb_btn_done)
		elif unlocked:
			badge.text = "AVAILABLE"
			badge.add_theme_color_override("font_color", COL_GREEN)
			btn.text = "START TRIAL"
			btn.disabled = false
			btn.add_theme_stylebox_override("normal", _sb_btn_start)
		else:
			badge.text = "LOCKED (ASC 1+)"
			badge.add_theme_color_override("font_color", COL_LOCKED)
			btn.text = "ASCEND 1x"
			btn.disabled = true
			btn.add_theme_stylebox_override("normal", _sb_btn_locked)
			btn.add_theme_stylebox_override("disabled", _sb_btn_locked)


func _load_trial_defs() -> Array[Dictionary]:
	if not FileAccess.file_exists(TRIALS_DATA_PATH):
		return FALLBACK_TRIALS.duplicate(true)
	var f: FileAccess = FileAccess.open(TRIALS_DATA_PATH, FileAccess.READ)
	if f == null:
		return FALLBACK_TRIALS.duplicate(true)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary and (parsed as Dictionary).get("trials") is Array:
		var out: Array[Dictionary] = []
		for item: Variant in (parsed as Dictionary)["trials"] as Array:
			if item is Dictionary:
				out.append(item as Dictionary)
		if not out.is_empty():
			return out
	return FALLBACK_TRIALS.duplicate(true)


func _build_styles() -> void:
	_sb_card = Club.box(Club.PANEL, Club.LINE, 12, 7, 1)
	_sb_card_done = Club.box(Color(0.14, 0.12, 0.04, 0.96), COL_GOLD, 12, 7, 2)
	_sb_btn_start = Club.box(Color(0.08, 0.30, 0.22, 0.98), COL_GREEN, 8, 4, 2)
	_sb_btn_done = Club.box(Color(0.28, 0.20, 0.05, 0.98), COL_GOLD, 8, 4, 2)
	_sb_btn_locked = Club.box(Color(0.10, 0.12, 0.18, 0.90), COL_LOCKED, 8, 4, 1)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "TrialsPanelRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(1020, 0)
	_panel.add_theme_stylebox_override("panel", Club.box(Club.NAVY, Club.GOLD, 16, 12, 2))
	center.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_panel.add_child(v)

	_build_header(v)
	_build_clubhouse_banner(v)
	_build_trial_rows(v)


func _build_header(parent: VBoxContainer) -> void:
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	parent.add_child(hdr)
	var icon := TextureRect.new()
	icon.texture = IconFactoryScript.get_icon("permit")
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(26, 26)
	hdr.add_child(icon)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 1)
	hdr.add_child(tv)
	tv.add_child(Club.label("ASCENSION MASTERY TRIALS  &  3D CLUBHOUSE", 18, Club.GOLD))
	_status_lbl = Club.label("ASCEND 1x TO UNLOCK MASTERY TRIALS", 12, COL_CYAN)
	tv.add_child(_status_lbl)

	_abandon_btn = Club.button("ABANDON TRIAL", Vector2(138, 34), 12)
	_abandon_btn.focus_mode = Control.FOCUS_NONE
	_abandon_btn.visible = false
	_abandon_btn.pressed.connect(func() -> void: trial_exit_requested.emit())
	hdr.add_child(_abandon_btn)

	var close_btn := Club.button("Close [F10]", Vector2(110, 34), 13)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(close_panel)
	hdr.add_child(close_btn)


func _build_clubhouse_banner(parent: VBoxContainer) -> void:
	var banner := PanelContainer.new()
	banner.add_theme_stylebox_override("panel", Club.box(Color(0.05, 0.14, 0.24, 0.96), COL_CYAN, 12, 8, 2))
	parent.add_child(banner)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	banner.add_child(row)
	var txt_v := VBoxContainer.new()
	txt_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt_v.add_theme_constant_override("separation", 2)
	row.add_child(txt_v)
	txt_v.add_child(Club.label("INTERACTIVE 3D CLUBHOUSE & LIVE DPS TRAINING DUMMY", 14, COL_GOLD))
	txt_v.add_child(Club.label("Walk your Trophy Showcase Yard, inspect evolved Cannons & Hired Crew, and test live swing DPS on an armored dummy!", 11, Club.PAPER))
	_clubhouse_btn = Club.button("3D CLUBHOUSE & DPS DUMMY", Vector2(246, 38), 13, true)
	_clubhouse_btn.focus_mode = Control.FOCUS_NONE
	_clubhouse_btn.pressed.connect(func() -> void: clubhouse_3d_requested.emit())
	row.add_child(_clubhouse_btn)


func _build_trial_rows(parent: VBoxContainer) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	parent.add_child(box)
	_trial_rows.clear()
	for spec: Dictionary in _trial_defs:
		var tid: String = str(spec.get("id", ""))
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _sb_card)
		box.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 10)
		info.add_child(top)
		top.add_child(Club.label(str(spec.get("name", tid)).to_upper(), 13, Club.GOLD))
		var badge := Club.label("LOCKED", 11, COL_MUTED)
		top.add_child(badge)
		var rules_txt: String = str(spec.get("rules_desc", spec.get("desc", "")))
		var perk_txt: String = str(spec.get("perk_label", spec.get("perk_desc", "")))
		info.add_child(Club.label("%s   ·   REWARD: %s" % [rules_txt, perk_txt], 11, Club.PAPER))

		var btn := Button.new()
		btn.text = "START TRIAL"
		btn.custom_minimum_size = Vector2(138, 32)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 12)
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.pressed.connect(func() -> void: trial_start_requested.emit(tid))
		row.add_child(btn)

		_trial_rows[tid] = {"card": card, "badge_lbl": badge, "start_btn": btn}
