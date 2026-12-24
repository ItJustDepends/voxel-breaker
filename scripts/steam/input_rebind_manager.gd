class_name InputRebindManager
extends RefCounted

## Milestone 13: Full KB+M & Gamepad InputMap Remapper with Conflict Swap & Config Persistence.
## Captures factory InputMap defaults on init so reset_action()/reset_all() are exact.

const MANAGED_ACTIONS: PackedStringArray = [
	"swing",
	"bunt",
	"serve",
	"jump",
	"dash",
	"toggle_shop",
	"deploy_echo_clone",
	"pause",
	"restart",
]

const ACTION_LABELS: Dictionary = {
	"swing": "Swing / Charge",
	"bunt": "Bunt / Deflect",
	"serve": "Serve Ball",
	"jump": "Jump",
	"dash": "Dash",
	"toggle_shop": "Command Deck",
	"deploy_echo_clone": "Echo Clone",
	"pause": "Pause / Menu",
	"restart": "Reset Stage",
}

const JOY_BUTTON_LABELS: Dictionary = {
	JOY_BUTTON_A: "A",
	JOY_BUTTON_B: "B",
	JOY_BUTTON_X: "X",
	JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Back",
	JOY_BUTTON_GUIDE: "Guide",
	JOY_BUTTON_START: "Start",
	JOY_BUTTON_LEFT_STICK: "L3",
	JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_LEFT_SHOULDER: "LB",
	JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-Up",
	JOY_BUTTON_DPAD_DOWN: "D-Down",
	JOY_BUTTON_DPAD_LEFT: "D-Left",
	JOY_BUTTON_DPAD_RIGHT: "D-Right",
}

const MOUSE_BUTTON_LABELS: Dictionary = {
	MOUSE_BUTTON_LEFT: "LMB",
	MOUSE_BUTTON_RIGHT: "RMB",
	MOUSE_BUTTON_MIDDLE: "MMB",
	MOUSE_BUTTON_XBUTTON1: "MB4",
	MOUSE_BUTTON_XBUTTON2: "MB5",
}

var _defaults: Dictionary = {} # action -> Array[InputEvent]


func _init() -> void:
	_ensure_managed_actions_exist()
	_capture_defaults()


func _ensure_managed_actions_exist() -> void:
	if not InputMap.has_action("deploy_echo_clone"):
		InputMap.add_action("deploy_echo_clone", 0.2)
		var key_ev := InputEventKey.new()
		key_ev.physical_keycode = KEY_Q
		InputMap.action_add_event("deploy_echo_clone", key_ev)
		var joy_ev := InputEventJoypadButton.new()
		joy_ev.button_index = JOY_BUTTON_LEFT_SHOULDER
		InputMap.action_add_event("deploy_echo_clone", joy_ev)
	for action: String in MANAGED_ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)


func _capture_defaults() -> void:
	_defaults.clear()
	for action: String in MANAGED_ACTIONS:
		var copies: Array[InputEvent] = []
		for ev: InputEvent in InputMap.action_get_events(action):
			copies.append(ev.duplicate())
		_defaults[action] = copies


func get_managed_actions() -> PackedStringArray:
	return MANAGED_ACTIONS


func get_action_display_name(action: String) -> String:
	return str(ACTION_LABELS.get(action, action.replace("_", " ").capitalize()))


func get_action_key_code(action: String) -> int:
	if not InputMap.has_action(action):
		return 0
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var kev: InputEventKey = ev as InputEventKey
			return int(kev.physical_keycode) if kev.physical_keycode != KEY_NONE else int(kev.keycode)
	return 0


func get_action_mouse_button(action: String) -> int:
	if not InputMap.has_action(action):
		return 0
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventMouseButton:
			return int((ev as InputEventMouseButton).button_index)
	return 0


func get_action_joy_button(action: String) -> int:
	if not InputMap.has_action(action):
		return -1
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton:
			return int((ev as InputEventJoypadButton).button_index)
	return -1


func rebind_key(action: String, keycode: int) -> bool:
	if not MANAGED_ACTIONS.has(action) or keycode <= 0:
		return false
	var prev_key: int = get_action_key_code(action)
	if prev_key == keycode:
		return true

	# Conflict swap across other managed actions bound to the same keycode
	for other: String in MANAGED_ACTIONS:
		if other == action:
			continue
		if _action_has_keycode(other, keycode):
			if prev_key > 0:
				_replace_keycode(other, keycode, prev_key)
			else:
				_remove_keycode(other, keycode)

	_set_primary_key(action, keycode)
	return true


func rebind_mouse(action: String, button_index: int) -> bool:
	if not MANAGED_ACTIONS.has(action) or button_index <= 0:
		return false
	var prev_mb: int = get_action_mouse_button(action)
	if prev_mb == button_index:
		return true
	_remove_kbm_events(action)
	var mev := InputEventMouseButton.new()
	mev.button_index = button_index as MouseButton
	InputMap.action_add_event(action, mev)
	return true


func rebind_joypad(action: String, btn_idx: int) -> bool:
	if not MANAGED_ACTIONS.has(action) or btn_idx < 0:
		return false
	var prev_btn: int = get_action_joy_button(action)
	if prev_btn == btn_idx:
		return true

	# Conflict swap across other managed actions bound to the same joypad button
	for other: String in MANAGED_ACTIONS:
		if other == action:
			continue
		if _action_has_joy_button(other, btn_idx):
			if prev_btn >= 0:
				_replace_joy_button(other, btn_idx, prev_btn)
			else:
				_remove_joy_button(other, btn_idx)

	_set_primary_joy_button(action, btn_idx)
	return true


func reset_action(action: String) -> bool:
	if not _defaults.has(action) or not InputMap.has_action(action):
		return false
	InputMap.action_erase_events(action)
	var defs: Array[InputEvent] = _defaults[action]
	for ev: InputEvent in defs:
		InputMap.action_add_event(action, ev.duplicate())
	return true


func reset_all() -> void:
	for action: String in MANAGED_ACTIONS:
		reset_action(action)


func get_action_key_label(action: String) -> String:
	if not InputMap.has_action(action):
		return "---"
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	for ev: InputEvent in events:
		if ev is InputEventKey:
			var kev: InputEventKey = ev as InputEventKey
			var code: Key = kev.physical_keycode if kev.physical_keycode != KEY_NONE else kev.keycode
			return OS.get_keycode_string(code)
	for ev: InputEvent in events:
		if ev is InputEventMouseButton:
			var idx: int = int((ev as InputEventMouseButton).button_index)
			return str(MOUSE_BUTTON_LABELS.get(idx, "MB%d" % idx))
	return "---"


func get_action_joy_label(action: String) -> String:
	if not InputMap.has_action(action):
		return "---"
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	for ev: InputEvent in events:
		if ev is InputEventJoypadButton:
			var idx: int = int((ev as InputEventJoypadButton).button_index)
			return str(JOY_BUTTON_LABELS.get(idx, "Btn%d" % idx))
	for ev: InputEvent in events:
		if ev is InputEventJoypadMotion:
			var axis: int = int((ev as InputEventJoypadMotion).axis)
			if axis == JOY_AXIS_TRIGGER_RIGHT:
				return "RT"
			if axis == JOY_AXIS_TRIGGER_LEFT:
				return "LT"
	return "---"


func serialize() -> Dictionary:
	var out: Dictionary = {}
	for action: String in MANAGED_ACTIONS:
		var entry: Dictionary = {}
		var kcode: int = get_action_key_code(action)
		var mbtn: int = get_action_mouse_button(action)
		var jbtn: int = get_action_joy_button(action)
		if kcode > 0:
			entry["key"] = kcode
		elif mbtn > 0:
			entry["mouse"] = mbtn
		if jbtn >= 0:
			entry["joy_btn"] = jbtn
		if not entry.is_empty():
			out[action] = entry
	return out


func deserialize(d: Dictionary) -> void:
	reset_all()
	if d.is_empty():
		return
	for action: String in MANAGED_ACTIONS:
		if not d.has(action) or not (d[action] is Dictionary):
			continue
		var entry: Dictionary = d[action] as Dictionary
		if entry.has("key"):
			var kcode: int = int(entry["key"])
			if kcode > 0:
				_set_primary_key(action, kcode)
		elif entry.has("mouse"):
			var mbtn: int = int(entry["mouse"])
			if mbtn > 0:
				_remove_kbm_events(action)
				var mev := InputEventMouseButton.new()
				mev.button_index = mbtn as MouseButton
				InputMap.action_add_event(action, mev)
		if entry.has("joy_btn"):
			var jbtn: int = int(entry["joy_btn"])
			if jbtn >= 0:
				_set_primary_joy_button(action, jbtn)


func _action_has_keycode(action: String, keycode: int) -> bool:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var kev: InputEventKey = ev as InputEventKey
			var code: int = int(kev.physical_keycode) if kev.physical_keycode != KEY_NONE else int(kev.keycode)
			if code == keycode:
				return true
	return false


func _replace_keycode(action: String, old_code: int, new_code: int) -> void:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var kev: InputEventKey = ev as InputEventKey
			var code: int = int(kev.physical_keycode) if kev.physical_keycode != KEY_NONE else int(kev.keycode)
			if code == old_code:
				InputMap.action_erase_event(action, ev)
				var rep := InputEventKey.new()
				rep.physical_keycode = new_code as Key
				InputMap.action_add_event(action, rep)
				return


func _remove_keycode(action: String, keycode: int) -> void:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var kev: InputEventKey = ev as InputEventKey
			var code: int = int(kev.physical_keycode) if kev.physical_keycode != KEY_NONE else int(kev.keycode)
			if code == keycode:
				InputMap.action_erase_event(action, ev)


func _remove_kbm_events(action: String) -> void:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey or ev is InputEventMouseButton:
			InputMap.action_erase_event(action, ev)


func _set_primary_key(action: String, keycode: int) -> void:
	_remove_kbm_events(action)
	var kev := InputEventKey.new()
	kev.physical_keycode = keycode as Key
	InputMap.action_add_event(action, kev)


func _action_has_joy_button(action: String, btn_idx: int) -> bool:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and int((ev as InputEventJoypadButton).button_index) == btn_idx:
			return true
	return false


func _replace_joy_button(action: String, old_btn: int, new_btn: int) -> void:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and int((ev as InputEventJoypadButton).button_index) == old_btn:
			InputMap.action_erase_event(action, ev)
			var rep := InputEventJoypadButton.new()
			rep.button_index = new_btn as JoyButton
			InputMap.action_add_event(action, rep)
			return


func _remove_joy_button(action: String, btn_idx: int) -> void:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and int((ev as InputEventJoypadButton).button_index) == btn_idx:
			InputMap.action_erase_event(action, ev)


func _set_primary_joy_button(action: String, btn_idx: int) -> void:
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton:
			InputMap.action_erase_event(action, ev)
	var jev := InputEventJoypadButton.new()
	jev.button_index = btn_idx as JoyButton
	InputMap.action_add_event(action, jev)
