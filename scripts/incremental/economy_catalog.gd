class_name EconomyCatalog
extends RefCounted

## Data-driven 5-Currency Incremental Demolition Upgrade Catalog across 6 crisp 1-row Tabs:
## CREW | BALLS (incl. Synergies) | ELEM (Elemental Mastery) | EXPAND | REFINE | ASCEND (Blueprints + Obsidian Relic Vault).
## Catalog entries live in res://data/economy_catalog.json and are hydrated on first access.

const CATALOG_PATH: String = "res://data/economy_catalog.json"

const TABS: PackedStringArray = ["CREW", "BALLS_BAT", "ELEM", "EXPAND", "REFINE", "ASCEND"]

const TAB_LABELS: Dictionary = {
	"CREW": "CREW",
	"BALLS_BAT": "BALLS",
	"ELEM": "ELEM",
	"EXPAND": "EXPAND",
	"REFINE": "REFINE",
	"ASCEND": "ASCEND",
}

const _INT_KEYS: PackedStringArray = [
	"max_level",
	"unit_id",
	"req_stage",
	"req_asc",
	"req_post_asc_stage",
]
const _FLOAT_KEYS: PackedStringArray = [
	"base_cost",
	"growth",
	"unlock_scrap",
	"scrap_cost",
]
const _FLOAT_MAP_KEYS: PackedStringArray = [
	"costs",
	"grants",
]

static var _all_entries: Array[Dictionary] = []
static var _by_id: Dictionary = {}
static var _by_tab: Dictionary = {}
static var _synergy_entries: Array[Dictionary] = []
static var _relic_entries: Array[Dictionary] = []
static var _initialized: bool = false


static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_all_entries = []
	_by_id = {}
	_by_tab = {}
	_synergy_entries = []
	_relic_entries = []
	for tab: String in TABS:
		_by_tab[tab] = [] as Array[Dictionary]

	var file: FileAccess = FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if file == null:
		push_error("EconomyCatalog: failed to open %s (err=%d)" % [CATALOG_PATH, FileAccess.get_open_error()])
		return
	var raw_text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_error("EconomyCatalog: invalid JSON root in %s" % CATALOG_PATH)
		return
	var entries_var: Variant = (parsed as Dictionary).get("entries", null)
	if not (entries_var is Array):
		push_error("EconomyCatalog: missing 'entries' array in %s" % CATALOG_PATH)
		return
	for item: Variant in entries_var as Array:
		if item is Dictionary:
			_add(_hydrate_entry(item as Dictionary))


static func _hydrate_entry(raw: Dictionary) -> Dictionary:
	var entry: Dictionary = raw.duplicate(false)
	for key: String in _INT_KEYS:
		if entry.has(key):
			entry[key] = int(entry[key])
	for key: String in _FLOAT_KEYS:
		if entry.has(key):
			entry[key] = float(entry[key])
	if entry.has("is_refinery"):
		entry["is_refinery"] = bool(entry["is_refinery"])
	for key: String in _FLOAT_MAP_KEYS:
		if entry.has(key) and entry[key] is Dictionary:
			var src_map: Dictionary = entry[key] as Dictionary
			var dst_map: Dictionary = {}
			for cur_key: Variant in src_map.keys():
				dst_map[str(cur_key)] = float(src_map[cur_key])
			entry[key] = dst_map
	if entry.has("accent") and entry["accent"] is Array:
		var rgba: Array = entry["accent"] as Array
		if rgba.size() >= 3:
			var a: float = float(rgba[3]) if rgba.size() >= 4 else 1.0
			entry["accent"] = Color(float(rgba[0]), float(rgba[1]), float(rgba[2]), a)
	return entry


static func _add(entry: Dictionary) -> void:
	# Normalize costs Dictionary so every entry supports multi-currency atomic spending
	if not entry.has("costs"):
		var cur: String = str(entry.get("currency", "scrap"))
		var base_c: float = float(entry.get("base_cost", 10.0))
		var cmap: Dictionary = {cur: base_c}
		var extra_s: float = float(entry.get("scrap_cost", 0.0))
		if extra_s > 0.0 and cur != "scrap":
			cmap["scrap"] = extra_s
		entry["costs"] = cmap

	_all_entries.append(entry)
	var id: String = str(entry["id"])
	var tab: String = str(entry["tab"])
	_by_id[id] = entry
	var tab_list: Array[Dictionary] = _by_tab[tab]
	tab_list.append(entry)
	if str(entry.get("section", "")) == "SYNERGIES":
		_synergy_entries.append(entry)
	elif str(entry.get("section", "")) == "RELICS":
		_relic_entries.append(entry)


static func get_all_entries() -> Array[Dictionary]:
	_ensure_init()
	return _all_entries


static func get_tab_entries(tab: String) -> Array[Dictionary]:
	_ensure_init()
	if tab == "SYNERGIES":
		return _synergy_entries
	if tab == "RELICS":
		return _relic_entries
	if _by_tab.has(tab):
		return _by_tab[tab]
	return []


static func get_entry(id: String) -> Dictionary:
	_ensure_init()
	if _by_id.has(id):
		return _by_id[id]
	return {}
