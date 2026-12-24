extends Node

## Persistent PC / Steam Deck settings manager (user://settings.cfg).
## Safely skips display/window mutations under headless mode and ensures the
## SFX audio bus exists before audio controllers initialize.

signal settings_changed(cfg: Dictionary)

const ReleaseConfigScript := preload("res://scripts/config/release_config.gd")
const InputRebindManagerScript := preload("res://scripts/steam/input_rebind_manager.gd")

const SETTINGS_PATH := "user://settings.cfg"

const FPS_CAP_OPTIONS: Array[int] = [0, 60, 120, 144]
const LOOK_SENSITIVITY_MIN: float = 0.001
const LOOK_SENSITIVITY_MAX: float = 0.008
const LOOK_SENSITIVITY_DEFAULT: float = 0.0028
const GAMEPAD_LOOK_SPEED_MIN: float = 0.8
const GAMEPAD_LOOK_SPEED_MAX: float = 6.0
const GAMEPAD_LOOK_SPEED_DEFAULT: float = 2.6
const GAMEPLAY_TEMPO_DEFAULT: int = 1         # 0=Fast Arcade, 1=Balanced, 2=Deliberate

var _is_headless: bool = false
var _confirm_player: AudioStreamPlayer
var rebind_manager: InputRebindManagerScript
var _settings: Dictionary = {
	"reduce_menu_motion": false,
	"window_mode": 0,                         # 0=Windowed, 1=Borderless, 2=Fullscreen
	"vsync": true,
	"fps_cap": 0,                             # 0=Uncapped, 60, 120, 144
	"bloom_enabled": true,
	"ssao_enabled": true,
	"shadow_quality": 2,                      # 0=Low, 1=Med, 2=High
	"master_vol": 0.85,                       # 0.0..1.0
	"sfx_vol": 0.85,                          # 0.0..1.0
	"music_vol": 0.65,                        # 0.0..1.0
	"rumble_enabled": true,
	"look_sensitivity": LOOK_SENSITIVITY_DEFAULT,
	"gamepad_look_speed": GAMEPAD_LOOK_SPEED_DEFAULT,
	"invert_y": false,
	"gameplay_tempo": GAMEPLAY_TEMPO_DEFAULT, # 0=Fast Arcade, 1=Balanced, 2=Deliberate
	"language": "en",
	"input_bindings": {},
}


func _init() -> void:
	rebind_manager = InputRebindManagerScript.new()


func _ready() -> void:
	_is_headless = (DisplayServer.get_name() == "headless")
	ReleaseConfigScript.load_translations_from_csv()
	if rebind_manager == null:
		rebind_manager = InputRebindManagerScript.new()
	ensure_sfx_bus()
	ensure_music_bus()
	_apply_platform_defaults()
	load_settings()
	apply_all_settings()


func _apply_platform_defaults() -> void:
	var on_deck := OS.has_environment("SteamDeck") and OS.get_environment("SteamDeck") != "0"
	if on_deck:
		_settings["window_mode"] = 1
		_settings["shadow_quality"] = 1
		_settings["ssao_enabled"] = false


func ensure_sfx_bus() -> int:
	var idx := AudioServer.get_bus_index("SFX")
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, "SFX")
		AudioServer.set_bus_send(idx, "Master")
	return idx


func ensure_music_bus() -> int:
	var idx := AudioServer.get_bus_index("Music")
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, "Music")
		AudioServer.set_bus_send(idx, "Master")
	return idx


func get_settings() -> Dictionary:
	return _settings.duplicate(true)


func get_value(key: String, default_val: Variant = null) -> Variant:
	return _settings.get(key, default_val)


func set_setting(key: String, value: Variant, save_now: bool = true) -> void:
	if not _settings.has(key):
		return
	var sanitized: Variant = _sanitize_value(key, value)
	_settings[key] = sanitized
	_apply_setting_key(key)
	settings_changed.emit(get_settings())
	if save_now:
		save_settings()


func apply_all_settings() -> void:
	ensure_sfx_bus()
	ensure_music_bus()
	_apply_window_mode()
	_apply_vsync()
	Engine.max_fps = int(_settings.get("fps_cap", 0))
	_apply_bus_volume("Master", float(_settings.get("master_vol", 0.85)))
	_apply_bus_volume("SFX", float(_settings.get("sfx_vol", 0.85)))
	_apply_bus_volume("Music", float(_settings.get("music_vol", 0.65)))
	TranslationServer.set_locale(str(_settings.get("language", "en")))
	if rebind_manager != null:
		var saved_binds: Variant = _settings.get("input_bindings", {})
		if saved_binds is Dictionary and not (saved_binds as Dictionary).is_empty():
			rebind_manager.deserialize(saved_binds as Dictionary)
	settings_changed.emit(get_settings())


func set_language(locale: String, save_now: bool = true) -> void:
	set_setting("language", locale, save_now)


func get_language() -> String:
	return str(_settings.get("language", "en"))


func get_supported_locales() -> Array[String]:
	return ReleaseConfigScript.get_supported_locales()


func save_input_bindings() -> void:
	if rebind_manager == null:
		return
	_settings["input_bindings"] = rebind_manager.serialize()
	settings_changed.emit(get_settings())
	save_settings()


func _apply_setting_key(key: String) -> void:
	match key:
		"window_mode":
			_apply_window_mode()
		"vsync":
			_apply_vsync()
		"fps_cap":
			Engine.max_fps = int(_settings.get("fps_cap", 0))
		"master_vol":
			_apply_bus_volume("Master", float(_settings.get("master_vol", 0.85)))
		"sfx_vol":
			ensure_sfx_bus()
			_apply_bus_volume("SFX", float(_settings.get("sfx_vol", 0.85)))
		"music_vol":
			ensure_music_bus()
			_apply_bus_volume("Music", float(_settings.get("music_vol", 0.65)))
		"language":
			TranslationServer.set_locale(str(_settings.get("language", "en")))
		"input_bindings":
			if rebind_manager != null and _settings["input_bindings"] is Dictionary:
				rebind_manager.deserialize(_settings["input_bindings"] as Dictionary)
		"look_sensitivity", "gamepad_look_speed", "invert_y", "rumble_enabled", "gameplay_tempo":
			# Propagated immediately via settings_changed signal to MainController / SteamBridge
			pass
		_:
			pass


func _apply_window_mode() -> void:
	if _is_headless:
		return
	var mode := int(_settings.get("window_mode", 0))
	match mode:
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)


func _apply_vsync() -> void:
	if _is_headless:
		return
	var vsync_on := bool(_settings.get("vsync", true))
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync_on else DisplayServer.VSYNC_DISABLED
	)


func _apply_bus_volume(bus_name: String, linear_vol: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var clamped := clampf(linear_vol, 0.0, 1.0)
	if clamped <= 0.001:
		AudioServer.set_bus_mute(idx, true)
	else:
		AudioServer.set_bus_mute(idx, false)
		AudioServer.set_bus_volume_db(idx, linear_to_db(clamped))


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return

	for key: String in _settings.keys():
		var section := _section_for_key(key)
		if cfg.has_section_key(section, key):
			_settings[key] = _sanitize_value(key, cfg.get_value(section, key, _settings[key]))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for key: String in _settings.keys():
		cfg.set_value(_section_for_key(key), key, _settings[key])
	cfg.save(SETTINGS_PATH)


func _section_for_key(key: String) -> String:
	match key:
		"master_vol", "sfx_vol", "music_vol":
			return "audio"
		"rumble_enabled", "look_sensitivity", "gamepad_look_speed", "invert_y", "input_bindings":
			return "input"
		"gameplay_tempo", "language":
			return "gameplay"
		_:
			return "video"


func _sanitize_value(key: String, value: Variant) -> Variant:
	match key:
		"window_mode":
			return clampi(int(value), 0, 2)
		"vsync", "bloom_enabled", "ssao_enabled", "rumble_enabled", "invert_y", "reduce_menu_motion":
			return bool(value)
		"fps_cap":
			var cap := int(value)
			return cap if cap in FPS_CAP_OPTIONS else 0
		"shadow_quality", "gameplay_tempo":
			return clampi(int(value), 0, 2)
		"master_vol", "sfx_vol", "music_vol":
			return clampf(float(value), 0.0, 1.0)
		"look_sensitivity":
			return clampf(float(value), LOOK_SENSITIVITY_MIN, LOOK_SENSITIVITY_MAX)
		"gamepad_look_speed":
			return clampf(float(value), GAMEPAD_LOOK_SPEED_MIN, GAMEPAD_LOOK_SPEED_MAX)
		"language":
			return ReleaseConfigScript.sanitize_locale(str(value))
		"input_bindings":
			return (value as Dictionary).duplicate(true) if value is Dictionary else {}
		_:
			return value

# Generate the short confirmation tone once. Use the same mixer as gameplay SFX.
func play_menu_confirm() -> void:
	if _is_headless:
		return
	if _confirm_player == null:
		var tone := AudioStreamWAV.new()
		tone.format = AudioStreamWAV.FORMAT_16_BITS
		tone.mix_rate = 22050
		var data := PackedByteArray()
		data.resize(3528)
		for i: int in range(1764):
			var t := float(i) / 22050.0
			var env := minf(1.0, t * 500.0) * exp(-55.0 * t)
			data.encode_s16(i * 2, int(23000.0 * env * sin(TAU * 740.0 * t)))
		tone.data = data
		_confirm_player = AudioStreamPlayer.new()
		_confirm_player.bus = "SFX"
		_confirm_player.volume_db = -20.0
		_confirm_player.stream = tone
		add_child(_confirm_player)
	_confirm_player.play()
