class_name InputGlyphs
extends RefCounted

## Milestone 13: Auto-switching input device detector & prompt glyph formatter.
## Supports KB+M, Xbox, PlayStation (DualSense/DualShock), and Steam Deck (1280x800).
## Pure RefCounted helper with zero Node dependencies.

enum Device {
	KBM = 0,
	XBOX = 1,
	PLAYSTATION = 2,
	STEAM_DECK = 3,
}

const DEVICE_NAMES: PackedStringArray = ["KB+M", "Xbox", "PlayStation", "Steam Deck"]

const _PROMPTS: Dictionary = {
	"swing": ["LMB", "RT", "R2", "R2"],
	"serve": ["LMB", "RT", "R2", "R2"],
	"bunt": ["RMB", "LT", "L2", "L2"],
	"jump": ["Space", "A", "Cross", "A"],
	"dash": ["Shift", "B", "Circle", "B"],
	"toggle_shop": ["Tab", "Y", "Triangle", "Y"],
	"deploy_echo_clone": ["Q", "LB", "L1", "L1"],
	"pause": ["Esc", "Menu", "Options", "Menu"],
	"restart": ["R", "View", "Create", "View"],
	"deck_prev": ["LB", "LB", "L1", "L1"],
	"deck_next": ["RB", "RB", "R1", "R1"],
}


static func detect_from_event(event: InputEvent, current: int, is_steam_deck: bool = false) -> int:
	if event == null:
		return current
	if event is InputEventKey or event is InputEventMouseButton:
		return Device.KBM
	if event is InputEventMouseMotion:
		if (event as InputEventMouseMotion).relative.length_squared() >= 16.0:
			return Device.KBM
		return current
	if event is InputEventJoypadButton:
		if not (event as InputEventJoypadButton).pressed:
			return current
		return detect_joypad_family(event.device, is_steam_deck)
	if event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) < 0.45:
			return current
		return detect_joypad_family(event.device, is_steam_deck)
	return current


static func detect_joypad_family(device_id: int = 0, is_steam_deck: bool = false) -> int:
	if is_steam_deck:
		return Device.STEAM_DECK
	var jname: String = Input.get_joy_name(maxi(0, device_id)).to_lower()
	if jname.contains("steam") or jname.contains("neptune") or jname.contains("deck"):
		return Device.STEAM_DECK
	if (
		jname.contains("ps4")
		or jname.contains("ps5")
		or jname.contains("dualsense")
		or jname.contains("dualshock")
		or jname.contains("playstation")
		or jname.contains("sony")
	):
		return Device.PLAYSTATION
	return Device.XBOX


static func get_prompt(action: String, device: int = Device.KBM) -> String:
	var d_idx: int = clampi(device, 0, 3)
	if _PROMPTS.has(action):
		var arr: Array = _PROMPTS[action] as Array
		return str(arr[d_idx])
	return action.to_upper()


static func get_deck_cycle_hints(device: int = Device.KBM) -> PackedStringArray:
	var d_idx: int = clampi(device, 0, 3)
	match d_idx:
		Device.PLAYSTATION:
			return PackedStringArray(["(L1)", "(R1)"])
		Device.STEAM_DECK:
			return PackedStringArray(["[L1]", "[R1]"])
		Device.XBOX:
			return PackedStringArray(["[LB]", "[RB]"])
		_:
			return PackedStringArray(["[Tab]", "[LB/RB]"])


static func get_device_name(device: int) -> String:
	var idx: int = clampi(device, 0, DEVICE_NAMES.size() - 1)
	return DEVICE_NAMES[idx]
