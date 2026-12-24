extends Node

## Runtime Steamworks bridge (GodotSteam GDExtension drop-in ready).
## Runs cleanly in offline mode with local user://save.cfg persistence when
## Steam or GodotSteam is unavailable (e.g., local dev or headless CI tests).
## Includes a prioritized 2-stage controller haptic envelope so minor hits
## never overwrite major explosions, tower collapses, or Meteor parries.

signal steam_status_changed(available: bool)
signal achievement_unlocked(achievement_id: String)
signal high_score_updated(new_high_score: int)

const ACH_FIRST_SWEET_SPOT := "ACH_FIRST_SWEET_SPOT"
const ACH_METEOR_STRIKE := "ACH_METEOR_STRIKE"
const ACH_STAGE_CLEAR_1 := "ACH_STAGE_CLEAR_1"
const ACH_CAMPAIGN_CLEAR := "ACH_CAMPAIGN_CLEAR"
const ACH_COMBO_25 := "ACH_COMBO_25"
const ACH_FIRST_REACTION := "ACH_FIRST_REACTION"
const ACH_TOWER_COLLAPSE := "ACH_TOWER_COLLAPSE"
const ACH_FROST_TURRET := "ACH_FROST_TURRET"
const ACH_MULTIBALL := "ACH_MULTIBALL"
const ACH_PARRY_FIREBALL := "ACH_PARRY_FIREBALL"
const ACH_FIRST_HIRE := "ACH_FIRST_HIRE"
const ACH_TEN_BALLS := "ACH_TEN_BALLS"
const ACH_GOLDEN_METEOR := "ACH_GOLDEN_METEOR"
const ACH_FIRST_ASCENSION := "ACH_FIRST_ASCENSION"
const ACH_ORBITAL_STRIKE := "ACH_ORBITAL_STRIKE"
const ACH_MILLION_SCRAP := "ACH_MILLION_SCRAP"
const ACH_BILLION_SCRAP := "ACH_BILLION_SCRAP"
const ACH_UNLOCK_ESSENCE := "ACH_UNLOCK_ESSENCE"
const ACH_UNLOCK_RELICS := "ACH_UNLOCK_RELICS"
const ACH_REFINERY_MASTER := "ACH_REFINERY_MASTER"

const LEADERBOARD_DAILY := "DAILY_HIGH_SCORE"
const SAVE_PATH := "user://save.cfg"
const CLOUD_SAVE_FILE := "voxel_slugger_save.json"
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const SettingsManagerScript := preload("res://scripts/steam/settings_manager.gd")

var steam_available: bool = false
var is_steam_deck: bool = false
var steam_id: int = 0
var persona_name: String = "Player"
var unlocked_achievements: Dictionary = {}

var _steam: Object = null
var _cached_high_score: int = 0
var _daily_records: Dictionary = {} # leaderboard_name -> {"score": int, "clear_ms": int, "persona": String, "updated_unix": int}
var _leaderboard_handle: int = 0
var _pending_leaderboard_score: int = -1
var _pending_daily_uploads: Dictionary = {} # leaderboard_name -> {"score": int, "clear_ms": int}
var _is_headless: bool = false
var _rumble_enabled: bool = true
var _settings_mgr: SettingsManagerScript = null
var _test_cloud_store: Dictionary = {}
var _use_test_cloud_store: bool = false

# Prioritized 2-stage haptic envelope state (zero allocations)
var _rumble_active: bool = false
var _rumble_priority: int = 0
var _rumble_elapsed: float = 0.0
var _rumble_s1_dur: float = 0.0
var _rumble_s1_weak: float = 0.0
var _rumble_s1_strong: float = 0.0
var _rumble_s2_dur: float = 0.0
var _rumble_s2_weak: float = 0.0
var _rumble_s2_strong: float = 0.0
var _rumble_in_stage2: bool = false


func _ready() -> void:
	_is_headless = (DisplayServer.get_name() == "headless")
	is_steam_deck = _detect_steam_deck_env()
	_bind_settings_manager()
	_load_local_save()
	_init_steam()
	_update_process_state()
	steam_status_changed.emit(steam_available)


func _exit_tree() -> void:
	if _rumble_active and not _is_headless:
		Input.stop_joy_vibration(0)
	_rumble_active = false
	_rumble_priority = 0


func _bind_settings_manager() -> void:
	_settings_mgr = get_node_or_null("/root/SettingsManager") as SettingsManagerScript
	if _settings_mgr != null:
		_rumble_enabled = bool(_settings_mgr.get_value("rumble_enabled", true))
		if _settings_mgr.has_signal("settings_changed"):
			var cb := Callable(self, "_on_settings_changed")
			if not _settings_mgr.is_connected("settings_changed", cb):
				_settings_mgr.connect("settings_changed", cb)


func _on_settings_changed(cfg: Dictionary) -> void:
	var next_enabled: bool = bool(cfg.get("rumble_enabled", true))
	_rumble_enabled = next_enabled
	if not _rumble_enabled and _rumble_active:
		if not _is_headless:
			Input.stop_joy_vibration(0)
		_clear_rumble_state()


func _process(delta: float) -> void:
	if steam_available and _steam != null and _steam.has_method("run_callbacks"):
		_steam.call("run_callbacks")
	if _rumble_active:
		_tick_rumble(delta)


func _update_process_state() -> void:
	set_process(steam_available or _rumble_active)


func _clear_rumble_state() -> void:
	_rumble_active = false
	_rumble_priority = 0
	_rumble_elapsed = 0.0
	_rumble_s1_dur = 0.0
	_rumble_s2_dur = 0.0
	_rumble_in_stage2 = false
	_update_process_state()


func _current_rumble_effective_strength() -> float:
	if not _rumble_active:
		return 0.0
	var total: float = _rumble_s1_dur + _rumble_s2_dur
	if total <= 1e-4:
		return 0.0
	var remaining_frac: float = clampf(1.0 - _rumble_elapsed / total, 0.0, 1.0)
	var cur_peak: float = (
		maxf(_rumble_s2_weak, _rumble_s2_strong)
		if _rumble_in_stage2
		else maxf(_rumble_s1_weak, _rumble_s1_strong)
	)
	return cur_peak * remaining_frac


func _tick_rumble(delta: float) -> void:
	_rumble_elapsed += maxf(0.0, delta)
	if not _rumble_in_stage2 and _rumble_elapsed >= _rumble_s1_dur:
		if _rumble_s2_dur > 0.005:
			_rumble_in_stage2 = true
			if not _is_headless and _rumble_enabled:
				Input.start_joy_vibration(0, _rumble_s2_weak, _rumble_s2_strong, _rumble_s2_dur)
		else:
			_clear_rumble_state()
			return

	if _rumble_elapsed >= (_rumble_s1_dur + _rumble_s2_dur):
		_clear_rumble_state()


func _detect_steam_deck_env() -> bool:
	if not OS.has_environment("SteamDeck"):
		return false
	var val := OS.get_environment("SteamDeck").strip_edges().to_lower()
	return val != "0" and val != "false"


func _init_steam() -> void:
	if not Engine.has_singleton("Steam"):
		steam_available = false
		return

	_steam = Engine.get_singleton("Steam")
	if _steam == null:
		steam_available = false
		return

	var init_ok := false
	if _steam.has_method("steamInitEx"):
		var res: Variant = _steam.call("steamInitEx")
		if res is Dictionary:
			init_ok = int(res.get("status", -1)) == 0
		elif res is bool:
			init_ok = res
	elif _steam.has_method("steamInit"):
		var res_legacy: Variant = _steam.call("steamInit")
		if res_legacy is Dictionary:
			var status := int(res_legacy.get("status", -1))
			init_ok = status == 0 or status == 1
		elif res_legacy is bool:
			init_ok = res_legacy

	steam_available = init_ok
	if not steam_available:
		return

	if _steam.has_method("isSteamRunningOnSteamDeck"):
		if bool(_steam.call("isSteamRunningOnSteamDeck")):
			is_steam_deck = true

	if _steam.has_method("getSteamID"):
		steam_id = int(_steam.call("getSteamID"))
	if _steam.has_method("getPersonaName"):
		persona_name = str(_steam.call("getPersonaName"))

	if _steam.has_signal("leaderboard_find_result"):
		var cb := Callable(self, "_on_leaderboard_find_result")
		if not _steam.is_connected("leaderboard_find_result", cb):
			_steam.connect("leaderboard_find_result", cb)
	if _steam.has_method("findLeaderboard"):
		_steam.call("findLeaderboard", LEADERBOARD_DAILY)

	_sync_from_steam_cloud()


func unlock_achievement(id: String) -> void:
	if id.is_empty():
		return
	if unlocked_achievements.has(id) and bool(unlocked_achievements[id]):
		return

	unlocked_achievements[id] = true
	_save_local_save()

	if steam_available and _steam != null:
		if _steam.has_method("setAchievement"):
			_steam.call("setAchievement", id)
		if _steam.has_method("storeStats"):
			_steam.call("storeStats")
		_write_steam_cloud()

	achievement_unlocked.emit(id)


func is_achievement_unlocked(id: String) -> bool:
	return bool(unlocked_achievements.get(id, false))


func submit_score(score: int) -> void:
	if score <= 0:
		return
	if score > _cached_high_score:
		save_high_score(score)

	if not steam_available or _steam == null:
		return

	if _leaderboard_handle > 0 and _steam.has_method("uploadLeaderboardScore"):
		_steam.call("uploadLeaderboardScore", score, true)
	else:
		_pending_leaderboard_score = maxi(_pending_leaderboard_score, score)
		if _steam.has_method("findLeaderboard"):
			_steam.call("findLeaderboard", LEADERBOARD_DAILY)


func save_high_score(score: int) -> void:
	var best := maxi(score, _cached_high_score)
	if best == _cached_high_score and FileAccess.file_exists(SAVE_PATH):
		return

	_cached_high_score = best
	_save_local_save()
	if steam_available:
		_write_steam_cloud()
	high_score_updated.emit(_cached_high_score)


func load_high_score() -> int:
	return _cached_high_score


func trigger_rumble(weak: float, strong: float, duration: float, priority: int = 1) -> void:
	if _is_headless or not _rumble_enabled:
		return
	var w: float = clampf(weak, 0.0, 1.0)
	var s: float = clampf(strong, 0.0, 1.0)
	var d: float = maxf(0.015, duration)
	var incoming_peak: float = maxf(w, s)

	if _rumble_active:
		if priority < _rumble_priority:
			return
		if priority == _rumble_priority and incoming_peak < _current_rumble_effective_strength() * 0.85:
			return

	_rumble_active = true
	_rumble_priority = priority
	_rumble_elapsed = 0.0
	_rumble_s1_dur = d
	_rumble_s1_weak = w
	_rumble_s1_strong = s
	_rumble_s2_dur = 0.0
	_rumble_s2_weak = 0.0
	_rumble_s2_strong = 0.0
	_rumble_in_stage2 = false

	Input.start_joy_vibration(0, w, s, d)
	_update_process_state()


func trigger_blast_rumble(intensity: float = 1.0, priority: int = 3) -> void:
	if _is_headless or not _rumble_enabled:
		return
	var clamped: float = clampf(intensity, 0.2, 1.25)
	var w1: float = clampf(0.85 * clamped, 0.0, 1.0)
	var s1: float = clampf(0.95 * clamped, 0.0, 1.0)
	var d1: float = 0.072
	var w2: float = clampf(0.18 * clamped, 0.0, 1.0)
	var s2: float = clampf(0.50 * clamped, 0.0, 1.0)
	var d2: float = clampf(0.18 * clamped, 0.12, 0.28)
	var incoming_peak: float = maxf(w1, s1)

	if _rumble_active:
		if priority < _rumble_priority:
			return
		if priority == _rumble_priority and incoming_peak < _current_rumble_effective_strength() * 0.85:
			return

	_rumble_active = true
	_rumble_priority = priority
	_rumble_elapsed = 0.0
	_rumble_s1_dur = d1
	_rumble_s1_weak = w1
	_rumble_s1_strong = s1
	_rumble_s2_dur = d2
	_rumble_s2_weak = w2
	_rumble_s2_strong = s2
	_rumble_in_stage2 = false

	Input.start_joy_vibration(0, w1, s1, d1)
	_update_process_state()


func trigger_collapse_rumble(mass_norm: float = 0.6) -> void:
	var m: float = clampf(mass_norm, 0.15, 1.0)
	trigger_rumble(0.14 * m, lerpf(0.28, 0.62, m), lerpf(0.24, 0.52, m), 2)


func get_status_text() -> String:
	if steam_available:
		return "STEAM DECK · ONLINE" if is_steam_deck else "STEAM · ONLINE"
	return "STEAM DECK · OFFLINE" if is_steam_deck else "OFFLINE MODE"


func set_test_cloud_store(store: Variant) -> void:
	## Unit-test hook for offline Steam Cloud simulation.
	## Pass a Dictionary to enable in-memory mock cloud storage, or null to disable.
	## Never touches local disk files.
	if store is Dictionary:
		_test_cloud_store = store as Dictionary
		_use_test_cloud_store = true
	else:
		_test_cloud_store = {}
		_use_test_cloud_store = false


func clear_test_cloud_store() -> void:
	_test_cloud_store = {}
	_use_test_cloud_store = false


func is_cloud_storage_available() -> bool:
	return _use_test_cloud_store or (steam_available and _steam != null)


func save_cloud_json(filename: String, json_text: String) -> bool:
	## Steam Remote Storage ONLY (or explicit in-memory test cloud store).
	## NEVER opens or overwrites local user:// save files, preserving SaveManager's
	## atomic write & backup rotation guarantees.
	var safe_name: String = _sanitize_cloud_filename(filename)

	if _use_test_cloud_store:
		if json_text.is_empty():
			_test_cloud_store.erase(safe_name)
		else:
			_test_cloud_store[safe_name] = json_text
		return true

	if not steam_available or _steam == null:
		return false

	if json_text.is_empty():
		if _steam.has_method("fileDelete"):
			if not _steam.has_method("fileExists") or bool(_steam.call("fileExists", safe_name)):
				var del_res: Variant = _steam.call("fileDelete", safe_name)
				return bool(del_res) if del_res is bool else (int(del_res) != 0)
			return true
		return false

	if _steam.has_method("fileWrite"):
		var bytes: PackedByteArray = json_text.to_utf8_buffer()
		var res: Variant = _steam.call("fileWrite", safe_name, bytes, bytes.size())
		return bool(res) if res is bool else (int(res) != 0)

	return false


func load_cloud_json(filename: String) -> String:
	## Steam Remote Storage ONLY (or explicit in-memory test cloud store).
	## NEVER falls back to reading local user:// save files.
	var safe_name: String = _sanitize_cloud_filename(filename)

	if _use_test_cloud_store:
		var val: Variant = _test_cloud_store.get(safe_name, "")
		return str(val) if val != null else ""

	if (
		steam_available
		and _steam != null
		and _steam.has_method("fileExists")
		and _steam.has_method("fileRead")
		and bool(_steam.call("fileExists", safe_name))
	):
		var size: int = 65536
		if _steam.has_method("getFileSize"):
			size = maxi(1, int(_steam.call("getFileSize", safe_name)))
		var res: Variant = _steam.call("fileRead", safe_name, size)
		if res is Dictionary and bool(res.get("ret", false)):
			var buf: Variant = res.get("buf", PackedByteArray())
			if buf is PackedByteArray:
				return (buf as PackedByteArray).get_string_from_utf8()

	return ""


func _sanitize_cloud_filename(filename: String) -> String:
	var normalized: String = filename.strip_edges().replace("\\", "/")
	var trimmed: String = normalized.get_file()
	if trimmed.is_empty() or trimmed == "." or trimmed == "..":
		return "incremental_save.json"
	return trimmed


func submit_daily_leaderboard_score(leaderboard_name: String, score: int, clear_ms: int) -> void:
	var lb: String = leaderboard_name.strip_edges()
	if lb.is_empty() or score <= 0:
		return
	var clean_ms: int = maxi(0, clear_ms)
	var prev: Dictionary = _daily_records.get(lb, {}) as Dictionary
	var prev_score: int = int(prev.get("score", 0))
	var prev_ms: int = int(prev.get("clear_ms", 0))
	var is_better: bool = (score > prev_score) or (score == prev_score and (prev_ms <= 0 or (clean_ms > 0 and clean_ms < prev_ms)))
	if is_better:
		_daily_records[lb] = {
			"score": score,
			"clear_ms": clean_ms,
			"persona": persona_name,
			"updated_unix": int(Time.get_unix_time_from_system()),
		}
		_save_local_save()
	if steam_available and _steam != null:
		_pending_daily_uploads[lb] = {"score": score, "clear_ms": clean_ms}
		if _steam.has_method("findOrCreateLeaderboard"):
			_steam.call("findOrCreateLeaderboard", lb, 2, 1)
		elif _steam.has_method("findLeaderboard"):
			_steam.call("findLeaderboard", lb)


func get_daily_leaderboard_entries(leaderboard_name: String) -> Array[Dictionary]:
	var lb: String = leaderboard_name.strip_edges()
	var out: Array[Dictionary] = []
	if not lb.is_empty() and _daily_records.has(lb):
		var rec: Dictionary = _daily_records[lb] as Dictionary
		out.append({
			"rank": 1,
			"leaderboard": lb,
			"persona": str(rec.get("persona", persona_name)),
			"score": int(rec.get("score", 0)),
			"clear_ms": int(rec.get("clear_ms", 0)),
			"updated_unix": int(rec.get("updated_unix", 0)),
		})
	elif lb.is_empty():
		var keys: Array = _daily_records.keys()
		keys.sort()
		keys.reverse()
		var rank_idx: int = 1
		for k: Variant in keys:
			var rec: Dictionary = _daily_records[k] as Dictionary
			out.append({
				"rank": rank_idx,
				"leaderboard": str(k),
				"persona": str(rec.get("persona", persona_name)),
				"score": int(rec.get("score", 0)),
				"clear_ms": int(rec.get("clear_ms", 0)),
				"updated_unix": int(rec.get("updated_unix", 0)),
			})
			rank_idx += 1
	return out


func list_workshop_stages() -> Array[Dictionary]:
	## Lists validated local user://custom_stages/*.vox entries plus subscribed Steam Workshop stages.
	var stages: Array[Dictionary] = CustomStageLoaderScript.list_local_custom_stages()
	if steam_available and _steam != null and _steam.has_method("getSubscribedItems"):
		var sub_ids: Variant = _steam.call("getSubscribedItems")
		if sub_ids is Array:
			for raw_id: Variant in sub_ids as Array:
				var item_id: int = int(raw_id)
				if item_id <= 0 or not _steam.has_method("getItemInstallInfo"):
					continue
				var info: Variant = _steam.call("getItemInstallInfo", item_id)
				if not (info is Dictionary) or not bool((info as Dictionary).get("ret", false)):
					continue
				var folder: String = str((info as Dictionary).get("folder", ""))
				if folder.is_empty():
					continue
				var dir := DirAccess.open(folder)
				if dir == null:
					continue
				dir.list_dir_begin()
				var fname: String = dir.get_next()
				while not fname.is_empty():
					if not dir.current_is_dir() and fname.to_lower().ends_with(".vox"):
						stages.append({
							"name": fname.get_basename(),
							"path": folder.path_join(fname),
							"source": "steam_workshop",
							"workshop_id": item_id,
							"ok": true,
						})
					fname = dir.get_next()
				dir.list_dir_end()
	return stages


func publish_workshop_stage(vox_path: String, title: String, description: String) -> Dictionary:
	## Validates a custom .vox stage and submits to Steam Workshop UGC when online (or saves manifest offline).
	var clean_path: String = vox_path.strip_edges()
	if clean_path.is_empty() or not FileAccess.file_exists(clean_path):
		return {"ok": false, "mode": "offline", "path": clean_path, "error": "File not found"}
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(clean_path)
	var check: Dictionary = CustomStageLoaderScript.validate_vox_bytes(bytes)
	if not bool(check.get("ok", false)):
		return {"ok": false, "mode": "offline", "path": clean_path, "error": str(check.get("error", "Invalid .vox"))}
	if steam_available and _steam != null and _steam.has_method("createItem"):
		_steam.call("createItem", 0, 0)
		return {"ok": true, "mode": "steam_workshop", "path": clean_path, "title": title, "description": description, "error": ""}
	return {"ok": true, "mode": "local_ready", "path": clean_path, "title": title, "description": description, "error": ""}


func _on_leaderboard_find_result(handle: int, found: int) -> void:
	if found == 1 and handle > 0:
		_leaderboard_handle = handle
		if _pending_leaderboard_score > 0 and _steam != null and _steam.has_method("uploadLeaderboardScore"):
			_steam.call("uploadLeaderboardScore", _pending_leaderboard_score, true)
			_pending_leaderboard_score = -1
		if not _pending_daily_uploads.is_empty() and _steam != null and _steam.has_method("uploadLeaderboardScore"):
			var lb_keys: Array = _pending_daily_uploads.keys()
			var first_lb: String = str(lb_keys[0])
			var item: Dictionary = _pending_daily_uploads[first_lb] as Dictionary
			_steam.call("uploadLeaderboardScore", int(item.get("score", 0)), true)
			_pending_daily_uploads.erase(first_lb)


func _load_local_save() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(SAVE_PATH)
	if err != OK:
		_cached_high_score = 0
		return

	_cached_high_score = maxi(0, int(cfg.get_value("progress", "high_score", 0)))
	var saved_daily: Variant = cfg.get_value("progress", "daily_records", {})
	if saved_daily is Dictionary:
		_daily_records = (saved_daily as Dictionary).duplicate(true)
	var saved_achs: Variant = cfg.get_value("progress", "achievements", [])
	if saved_achs is Array:
		for ach_id: Variant in saved_achs:
			unlocked_achievements[str(ach_id)] = true


func _save_local_save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "high_score", _cached_high_score)
	cfg.set_value("progress", "daily_records", _daily_records)
	var ach_list: Array[String] = []
	for k: Variant in unlocked_achievements.keys():
		if bool(unlocked_achievements[k]):
			ach_list.append(str(k))
	cfg.set_value("progress", "achievements", ach_list)
	cfg.save(SAVE_PATH)


func _sync_from_steam_cloud() -> void:
	if not steam_available or _steam == null:
		return
	if not _steam.has_method("fileExists") or not _steam.has_method("fileRead"):
		return
	if not bool(_steam.call("fileExists", CLOUD_SAVE_FILE)):
		return

	var size := 4096
	if _steam.has_method("getFileSize"):
		size = maxi(1, int(_steam.call("getFileSize", CLOUD_SAVE_FILE)))

	var res: Variant = _steam.call("fileRead", CLOUD_SAVE_FILE, size)
	if not (res is Dictionary) or not bool(res.get("ret", false)):
		return
	var buf: Variant = res.get("buf", PackedByteArray())
	if not (buf is PackedByteArray):
		return

	var text: String = (buf as PackedByteArray).get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return

	var cloud_score := int(parsed.get("high_score", 0))
	if cloud_score > _cached_high_score:
		_cached_high_score = cloud_score
		_save_local_save()
		high_score_updated.emit(_cached_high_score)

	var cloud_achs: Variant = parsed.get("achievements", [])
	if cloud_achs is Array:
		for ach_id: Variant in cloud_achs:
			unlocked_achievements[str(ach_id)] = true
		_save_local_save()


func _write_steam_cloud() -> void:
	if not steam_available or _steam == null or not _steam.has_method("fileWrite"):
		return
	var ach_list: Array[String] = []
	for k: Variant in unlocked_achievements.keys():
		if bool(unlocked_achievements[k]):
			ach_list.append(str(k))
	var payload := {
		"high_score": _cached_high_score,
		"achievements": ach_list,
	}
	var bytes := JSON.stringify(payload).to_utf8_buffer()
	_steam.call("fileWrite", CLOUD_SAVE_FILE, bytes, bytes.size())
