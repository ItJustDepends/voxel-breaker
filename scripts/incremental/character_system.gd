class_name CharacterSystem
extends RefCounted

## Milestone 10: Data-driven Playable Character & Weapon Archetype Catalog Loader.
## Unlocks strictly via existing Relics + Stage/Boss/Ascension milestones (zero new currencies).
## Pure RefCounted simulation module (zero Node or rendering dependencies).

const DATA_PATH: String = "res://data/characters_catalog.json"
const DEFAULT_CHARACTER_ID: String = "slugger"
const VALID_CHARACTER_IDS: PackedStringArray = ["slugger", "bulldozer", "ace", "alchemist"]

const _INT_KEYS: PackedStringArray = [
	"archetype",
	"cost_relics",
	"req_stage",
	"req_ascensions",
	"multi_hit_cap",
	"base_elem_charges",
]
const _FLOAT_KEYS: PackedStringArray = [
	"move_speed_mult",
	"reach_mult",
	"recovery_mult",
	"sweet_spot_mult",
	"crater_bonus",
	"armor_pen_mult",
	"echo_cd_mult",
]
const _BOOL_KEYS: PackedStringArray = [
	"starter",
	"magnus_spin",
	"aoe_turret_deflect",
	"dual_elem_primer",
]

static var _all_characters: Array[Dictionary] = []
static var _by_id: Dictionary = {}
static var _initialized: bool = false


static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_all_characters = []
	_by_id = {}

	var file: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("CharacterSystem: failed to open %s (err=%d)" % [DATA_PATH, FileAccess.get_open_error()])
		return
	var raw_text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_error("CharacterSystem: invalid JSON root in %s" % DATA_PATH)
		return
	var chars_var: Variant = (parsed as Dictionary).get("characters", null)
	if not (chars_var is Array):
		push_error("CharacterSystem: missing 'characters' array in %s" % DATA_PATH)
		return
	for entry: Variant in chars_var as Array:
		if entry is Dictionary:
			var hydrated: Dictionary = _hydrate_character(entry as Dictionary)
			var cid: String = str(hydrated.get("id", ""))
			if not cid.is_empty():
				_all_characters.append(hydrated)
				_by_id[cid] = hydrated


static func _hydrate_character(raw: Dictionary) -> Dictionary:
	var c: Dictionary = raw.duplicate(false)
	c["id"] = str(c.get("id", "")).strip_edges().to_lower()
	c["name"] = str(c.get("name", ""))
	c["title"] = str(c.get("title", ""))
	c["weapon_name"] = str(c.get("weapon_name", "Demolition Bat"))
	c["req_boss"] = str(c.get("req_boss", "")).strip_edges().to_lower()
	c["desc"] = str(c.get("desc", ""))
	for key: String in _INT_KEYS:
		c[key] = int(c.get(key, 0))
	for key: String in _FLOAT_KEYS:
		c[key] = float(c.get(key, 1.0 if key.ends_with("_mult") else 0.0))
	for key: String in _BOOL_KEYS:
		c[key] = bool(c.get(key, false))
	var col_v: Variant = c.get("accent_color", null)
	if col_v is Array:
		var rgba: Array = col_v as Array
		if rgba.size() >= 3:
			var a: float = float(rgba[3]) if rgba.size() >= 4 else 1.0
			c["accent_color"] = Color(float(rgba[0]), float(rgba[1]), float(rgba[2]), a)
		else:
			c["accent_color"] = Color.WHITE
	elif not (col_v is Color):
		c["accent_color"] = Color.WHITE
	return c


static func get_all_characters() -> Array[Dictionary]:
	_ensure_init()
	return _all_characters


static func get_character(id: String) -> Dictionary:
	_ensure_init()
	var key: String = id.strip_edges().to_lower()
	if _by_id.has(key):
		return _by_id[key]
	return {}


static func is_valid_id(id: String) -> bool:
	_ensure_init()
	return _by_id.has(id.strip_edges().to_lower())


static func can_unlock(id: String, econ: Variant) -> bool:
	var spec: Dictionary = get_character(id)
	if spec.is_empty() or econ == null:
		return false
	var cid: String = str(spec["id"])
	if econ.is_character_unlocked(cid):
		return false
	var req_stage: int = int(spec.get("req_stage", 0))
	var req_boss: String = str(spec.get("req_boss", ""))
	var req_asc: int = int(spec.get("req_ascensions", 0))
	var cost_relics: int = int(spec.get("cost_relics", 0))

	if req_stage > 0 and not req_boss.is_empty():
		if econ.highest_stage_cleared < req_stage and not econ.is_boss_defeated(req_boss):
			return false
	else:
		if req_stage > 0 and econ.highest_stage_cleared < req_stage:
			return false
		if not req_boss.is_empty() and not econ.is_boss_defeated(req_boss):
			return false
	if req_asc > 0 and econ.total_ascensions < req_asc:
		return false
	if cost_relics > 0 and not econ.ledger.can_afford({"relics": float(cost_relics)}):
		return false
	return true


static func get_unlock_requirement_text(id: String) -> String:
	var spec: Dictionary = get_character(id)
	if spec.is_empty():
		return ""
	if bool(spec.get("starter", false)):
		return "Starter (Unlocked)"
	var parts: PackedStringArray = []
	var req_stage: int = int(spec.get("req_stage", 0))
	var req_boss: String = str(spec.get("req_boss", ""))
	var req_asc: int = int(spec.get("req_ascensions", 0))
	var cost_relics: int = int(spec.get("cost_relics", 0))
	if req_stage > 0 and not req_boss.is_empty():
		parts.append("Stage %d (%s)" % [req_stage, req_boss.replace("_", " ").capitalize()])
	elif req_stage > 0:
		parts.append("Stage %d" % req_stage)
	elif not req_boss.is_empty():
		parts.append(req_boss.replace("_", " ").capitalize())
	if req_asc > 0:
		parts.append("Ascension %d" % req_asc)
	if cost_relics > 0:
		parts.append("%d Relics" % cost_relics)
	return " + ".join(parts)
