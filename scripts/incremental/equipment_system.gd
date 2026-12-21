class_name EquipmentSystem
extends RefCounted

## Milestone 8: 5-Slot Boss Equipment & Rare Gear Catalog Loader.
## Pure RefCounted module (zero Node or rendering dependencies).

const DATA_PATH: String = "res://data/equipment_catalog.json"
const SLOTS: PackedStringArray = ["bat", "gloves", "helmet", "boots", "backpack"]

static var _all_items: Array[Dictionary] = []
static var _by_id: Dictionary = {}
static var _by_slot: Dictionary = {}
static var _by_boss: Dictionary = {}
static var _initialized: bool = false


static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_all_items = []
	_by_id = {}
	_by_slot = {}
	_by_boss = {}
	for slot: String in SLOTS:
		_by_slot[slot] = [] as Array[Dictionary]

	var file: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("EquipmentSystem: failed to open %s (err=%d)" % [DATA_PATH, FileAccess.get_open_error()])
		return
	var raw_text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_error("EquipmentSystem: invalid JSON root in %s" % DATA_PATH)
		return
	var items_var: Variant = (parsed as Dictionary).get("items", null)
	if not (items_var is Array):
		push_error("EquipmentSystem: missing 'items' array in %s" % DATA_PATH)
		return
	for entry: Variant in items_var as Array:
		if entry is Dictionary:
			_register_item(_hydrate_item(entry as Dictionary))


static func _hydrate_item(raw: Dictionary) -> Dictionary:
	var item: Dictionary = raw.duplicate(false)
	item["id"] = str(item.get("id", "")).strip_edges()
	item["name"] = str(item.get("name", ""))
	item["slot"] = str(item.get("slot", "bat")).strip_edges().to_lower()
	item["rarity"] = str(item.get("rarity", "rare")).strip_edges().to_lower()
	item["source_boss"] = str(item.get("source_boss", "")).strip_edges().to_lower()
	item["effect"] = str(item.get("effect", "")).strip_edges()
	item["desc"] = str(item.get("desc", ""))
	var sb_out: Dictionary = {}
	var sb_v: Variant = item.get("stat_bonus", {})
	if sb_v is Dictionary:
		for k: Variant in (sb_v as Dictionary).keys():
			sb_out[str(k)] = float((sb_v as Dictionary)[k])
	item["stat_bonus"] = sb_out
	return item


static func _register_item(item: Dictionary) -> void:
	var id: String = str(item.get("id", ""))
	if id.is_empty():
		return
	var slot: String = str(item.get("slot", "bat"))
	var boss: String = str(item.get("source_boss", ""))
	_all_items.append(item)
	_by_id[id] = item
	if not _by_slot.has(slot):
		_by_slot[slot] = [] as Array[Dictionary]
	var slot_list: Array[Dictionary] = _by_slot[slot]
	slot_list.append(item)
	if not boss.is_empty():
		_by_boss[boss] = id


static func get_all_items() -> Array[Dictionary]:
	_ensure_init()
	return _all_items


static func get_slot_items(slot: String) -> Array[Dictionary]:
	_ensure_init()
	var key: String = slot.strip_edges().to_lower()
	if _by_slot.has(key):
		return _by_slot[key]
	return []


static func get_item(id: String) -> Dictionary:
	_ensure_init()
	if _by_id.has(id):
		return _by_id[id]
	return {}


static func get_boss_drop_id(boss_id: String) -> String:
	_ensure_init()
	var key: String = boss_id.strip_edges().to_lower()
	return str(_by_boss.get(key, ""))


static func is_valid_id(id: String) -> bool:
	_ensure_init()
	return _by_id.has(id)
