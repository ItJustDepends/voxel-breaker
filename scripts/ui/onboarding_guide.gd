class_name OnboardingGuide
extends Control

## Compact First-60s Starter Checklist shown ONLY for brand-new saves
## (total_ascensions == 0 and highest_stage_cleared == 0). Automatically hides when
## ContractCard is active, when not in live play, or shortly after all 4 steps complete.
## Zero per-frame allocations; 1280x800 safe (upper-left slot x=14..326, y=114..248).

const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const InputGlyphsScript := preload("res://scripts/ui/input_glyphs.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_MUTED := Color(0.72, 0.82, 0.94, 1.0)

const STEP_LABELS: PackedStringArray = [
	"Serve & smash voxels [LMB / RT]",
	"Open THE DUGOUT [Tab / Y] & buy 1st Upgrade",
	"Hire your 1st Crew Worker",
	"Try Manager Mode [M] to watch & manage",
]

var _wrap: MarginContainer
var _panel: PanelContainer
var _heading: Label
var _step_lbls: Array[Label] = []
var _done_flags: Array[bool] = [false, false, false, false]
var _all_done_timer: float = -1.0
var _dismissed: bool = false
var _last_sig: int = -1
var _input_device: int = InputGlyphsScript.Device.KBM
var _swing_count: int = 0
var _active_play_sec: float = 0.0
var _last_swing_phase: int = -1
var _tracking_live: bool = false

const AUTO_FADE_SWINGS: int = 3
const AUTO_FADE_PLAY_SEC: float = 20.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()


func _process(delta: float) -> void:
	if _tracking_live and not _dismissed and _all_done_timer < 0.0:
		_active_play_sec += delta
		if _active_play_sec >= AUTO_FADE_PLAY_SEC:
			_all_done_timer = 1.0
	if _all_done_timer > 0.0 and _panel != null:
		_all_done_timer = maxf(0.0, _all_done_timer - delta)
		_panel.modulate.a = 1.0 if _all_done_timer > 0.6 else clampf(_all_done_timer / 0.6, 0.0, 1.0)
		if _all_done_timer <= 0.0:
			_dismissed = true
			_wrap.visible = false


func is_guide_visible() -> bool:
	return _wrap != null and _wrap.visible


func set_input_device(device: int) -> void:
	if _input_device == device:
		return
	_input_device = device
	_last_sig = -1


func mark_manager_mode_tried() -> void:
	_done_flags[3] = true
	_last_sig = -1


func _step_text(idx: int) -> String:
	if idx == 0:
		return "Serve & smash voxels [%s]" % InputGlyphsScript.get_prompt("serve", _input_device)
	if idx == 1:
		return "Buy an upgrade in the Dugout [%s]" % InputGlyphsScript.get_prompt("toggle_shop", _input_device)
	return STEP_LABELS[idx]


func update_from_sim(sim: GameSim, events: Array[Dictionary], is_live: bool, suppressed: bool, contract_visible: bool = false, is_manager_mode: bool = false) -> void:
	if _wrap == null or sim == null or sim.economy == null:
		return
	var econ: EconomyStateScript = sim.economy
	if _dismissed or econ.total_ascensions > 0 or econ.highest_stage_cleared > 0:
		_tracking_live = false
		if _wrap.visible:
			_wrap.visible = false
		return

	if _last_sig == -1:
		_swing_count = 0
		_active_play_sec = 0.0
		_last_swing_phase = sim.swing_phase

	# Track 4 starter milestones + swing count auto-fade
	if sim.phase == VoxelTypes.GamePhase.PLAYING:
		_done_flags[0] = true
	if not econ.levels.is_empty():
		_done_flags[1] = true
	if econ.get_total_crew_count() > 0:
		_done_flags[2] = true
	if is_manager_mode or sim.sweet_spot_streak > 0:
		_done_flags[3] = true
	var counted_swing: bool = false
	if sim.swing_phase == VoxelTypes.SwingPhase.ACTIVE and _last_swing_phase != VoxelTypes.SwingPhase.ACTIVE:
		_swing_count += 1
		counted_swing = true
	_last_swing_phase = sim.swing_phase
	for ev: Dictionary in events:
		if str(ev.get("type", "")) == "bat_hit":
			if not counted_swing:
				_swing_count += 1
				counted_swing = true
			if int(ev.get("grade", 0)) == VoxelTypes.HitGrade.SWEET_SPOT:
				_done_flags[3] = true

	var should_show: bool = is_live and not suppressed and not _dismissed
	_tracking_live = should_show and sim.phase == VoxelTypes.GamePhase.PLAYING
	if _wrap.visible != should_show:
		_wrap.visible = should_show
	var target_top: float = 304.0 if contract_visible else 114.0
	if not is_equal_approx(_wrap.offset_top, target_top):
		_wrap.offset_top = target_top
		_wrap.offset_bottom = target_top + 138.0

	var mask: int = (
		(1 if _done_flags[0] else 0)
		| (2 if _done_flags[1] else 0)
		| (4 if _done_flags[2] else 0)
		| (8 if _done_flags[3] else 0)
	)
	if mask != _last_sig:
		_last_sig = mask
		var current := _done_flags.find(false)
		_heading.text = "QUICK START   %d / 4" % (current + 1) if current >= 0 else "QUICK START COMPLETE"
		for i: int in range(STEP_LABELS.size()):
			_step_lbls[i].visible = i == current
			_step_lbls[i].text = _step_text(i)
		if mask == 15 and _all_done_timer < 0.0:
			_all_done_timer = 2.5
	if _swing_count >= AUTO_FADE_SWINGS and _all_done_timer < 0.0:
		_all_done_timer = 1.2


func _build_ui() -> void:
	_wrap = MarginContainer.new()
	_wrap.name = "OnboardingWrap"
	_wrap.anchor_left = 0.0
	_wrap.anchor_right = 0.0
	_wrap.anchor_top = 0.0
	_wrap.anchor_bottom = 0.0
	_wrap.offset_left = 14
	_wrap.offset_top = 114
	_wrap.offset_right = 330
	_wrap.offset_bottom = 252
	_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wrap.visible = false
	add_child(_wrap)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(310, 0)
	_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_theme_stylebox_override("panel", Club.box(Color(0.036, 0.056, 0.112, 0.84), Color(0.45, 0.64, 0.85, 0.35), 10, 12, 1))
	_wrap.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(v)
	_heading = Club.label("QUICK START", 12, Club.MUTED)
	v.add_child(_heading)

	_step_lbls.clear()
	for i: int in range(STEP_LABELS.size()):
		var lbl := Club.label(STEP_LABELS[i], 15, Color.WHITE)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.visible = false
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(lbl)
		_step_lbls.append(lbl)
