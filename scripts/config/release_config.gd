class_name ReleaseConfig
extends RefCounted

## Milestone 13: Steam Next Fest Demo Flag & Zero-Import Runtime CSV Localization.
## Pure RefCounted module (zero Node or rendering dependencies; works in cold headless CI).

const IS_DEMO_BUILD: bool = false
const DEMO_MAX_STAGE: int = 10
const DEFAULT_TRANSLATIONS_PATH: String = "res://translations/en.csv"
const SUPPORTED_LOCALES: PackedStringArray = ["en", "es", "de", "ja"]
const LOCALE_LABELS: Dictionary = {
	"en": "English",
	"es": "Español",
	"de": "Deutsch",
	"ja": "日本語",
}

static var _demo_override: int = -1 # -1=default const, 0=force retail, 1=force demo
static var _translations_loaded: bool = false
static var _loaded_path: String = ""
static var _loaded_locale_count: int = 0


static func set_demo_override_for_test(enabled: int) -> void:
	_demo_override = clampi(enabled, -1, 1)


static func is_demo_build() -> bool:
	if _demo_override >= 0:
		return _demo_override == 1
	return IS_DEMO_BUILD


static func is_stage_demo_capped(stage_number: int) -> bool:
	return is_demo_build() and stage_number > DEMO_MAX_STAGE


static func get_demo_cta_text() -> String:
	var translated: String = TranslationServer.translate("UI_DEMO_WISHLIST")
	if not translated.is_empty() and translated != "UI_DEMO_WISHLIST":
		return translated
	return "DEMO COMPLETE! Wishlist Voxel Slugger on Steam for 50+ Stages, 5 Bosses & Ascension!"


static func get_supported_locales() -> Array[String]:
	var out: Array[String] = []
	for loc: String in SUPPORTED_LOCALES:
		out.append(loc)
	return out


static func get_locale_label(locale: String) -> String:
	var key: String = locale.strip_edges().to_lower()
	return str(LOCALE_LABELS.get(key, "English"))


static func sanitize_locale(locale: String) -> String:
	var key: String = locale.strip_edges().to_lower()
	if key.length() > 2 and key.contains("_"):
		key = key.split("_")[0]
	elif key.length() > 2 and key.contains("-"):
		key = key.split("-")[0]
	return key if SUPPORTED_LOCALES.has(key) else "en"


static func load_translations_from_csv(path: String = DEFAULT_TRANSLATIONS_PATH, force: bool = false) -> int:
	if _translations_loaded and not force and _loaded_path == path:
		return _loaded_locale_count

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("ReleaseConfig: failed to open translation CSV %s (err=%d)" % [path, FileAccess.get_open_error()])
		return 0

	var header: PackedStringArray = file.get_csv_line()
	if header.size() < 2:
		file.close()
		push_error("ReleaseConfig: invalid CSV header in %s" % path)
		return 0

	var translations: Array[Translation] = []
	var col_locales: PackedStringArray = []
	for col: int in range(1, header.size()):
		var loc: String = header[col].strip_edges().to_lower()
		if loc.is_empty():
			continue
		var tr_obj := Translation.new()
		tr_obj.locale = loc
		translations.append(tr_obj)
		col_locales.append(loc)

	while not file.eof_reached():
		var row: PackedStringArray = file.get_csv_line()
		if row.is_empty():
			continue
		var msg_key: String = row[0].strip_edges()
		if msg_key.is_empty() or msg_key.begins_with("#"):
			continue
		for idx: int in range(translations.size()):
			var col_idx: int = idx + 1
			if col_idx < row.size():
				var msg_val: String = row[col_idx]
				if not msg_val.is_empty():
					translations[idx].add_message(msg_key, msg_val)
	file.close()

	for tr_obj: Translation in translations:
		TranslationServer.add_translation(tr_obj)

	_translations_loaded = true
	_loaded_path = path
	_loaded_locale_count = translations.size()
	return _loaded_locale_count
