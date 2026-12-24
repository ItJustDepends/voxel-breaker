class_name ProjectileEvolution
extends RefCounted

## Milestone 5 + 12 Data-Driven Projectile Evolution Trees (6 Element Trees, 21 Unlockable Nodes).
## Loads res://data/projectile_evolutions.json on first access with full typed coercion.

const DATA_PATH: String = "res://data/projectile_evolutions.json"

const ELEMENT_TREES: PackedInt32Array = [0, 1, 2, 3, 4, 5]
const TREE_NAMES: Dictionary = {
	0: "Standard",
	1: "Fire",
	2: "Frost",
	3: "Lightning",
	4: "Poison",
	5: "Void",
}

const _INT_KEYS: PackedStringArray = ["element", "tier", "cost_shards"]
const _FLOAT_KEYS: PackedStringArray = [
	"cost_scrap",
	"cost_essence",
	"dmg_mult",
	"crater_mult",
	"scale_mult",
]
const _COLOR_KEYS: PackedStringArray = ["core_color", "trail_color"]

static var _all_nodes: Array[Dictionary] = []
static var _by_id: Dictionary = {}
static var _by_element: Dictionary = {}
static var _initialized: bool = false


static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_all_nodes = []
	_by_id = {}
	_by_element = {}
	for elem_id: int in ELEMENT_TREES:
		_by_element[elem_id] = [] as Array[Dictionary]

	var file: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("ProjectileEvolution: failed to open %s (err=%d)" % [DATA_PATH, FileAccess.get_open_error()])
		return
	var raw_text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_error("ProjectileEvolution: invalid JSON root in %s" % DATA_PATH)
		return
	var nodes_var: Variant = (parsed as Dictionary).get("nodes", null)
	if not (nodes_var is Array):
		push_error("ProjectileEvolution: missing 'nodes' array in %s" % DATA_PATH)
		return
	for item: Variant in nodes_var as Array:
		if item is Dictionary:
			_register_node(_hydrate_node(item as Dictionary))


static func _hydrate_node(raw: Dictionary) -> Dictionary:
	var node: Dictionary = raw.duplicate(false)
	node["id"] = str(node.get("id", "")).strip_edges()
	node["name"] = str(node.get("name", ""))
	node["branch"] = str(node.get("branch", "A"))
	node["parent_id"] = str(node.get("parent_id", "")).strip_edges()
	node["special"] = str(node.get("special", ""))
	node["desc"] = str(node.get("desc", ""))
	for key: String in _INT_KEYS:
		node[key] = int(node.get(key, 0))
	for key: String in _FLOAT_KEYS:
		node[key] = float(node.get(key, 1.0 if key.ends_with("_mult") else 0.0))
	for key: String in _COLOR_KEYS:
		var v: Variant = node.get(key, null)
		if v is Array:
			var rgba: Array = v as Array
			if rgba.size() >= 3:
				var a: float = float(rgba[3]) if rgba.size() >= 4 else 1.0
				node[key] = Color(float(rgba[0]), float(rgba[1]), float(rgba[2]), a)
			else:
				node[key] = Color.WHITE
		elif not (v is Color):
			node[key] = Color.WHITE
	return node


static func _register_node(node: Dictionary) -> void:
	var id: String = str(node.get("id", ""))
	if id.is_empty():
		return
	var elem_id: int = int(node.get("element", 0))
	_all_nodes.append(node)
	_by_id[id] = node
	if not _by_element.has(elem_id):
		_by_element[elem_id] = [] as Array[Dictionary]
	var tree_list: Array[Dictionary] = _by_element[elem_id]
	tree_list.append(node)


static func get_all_nodes() -> Array[Dictionary]:
	_ensure_init()
	return _all_nodes


static func get_node(evo_id: String) -> Dictionary:
	_ensure_init()
	if _by_id.has(evo_id):
		return _by_id[evo_id]
	return {}


static func get_tree_nodes(element_id: int) -> Array[Dictionary]:
	_ensure_init()
	if _by_element.has(element_id):
		return _by_element[element_id]
	return []


static func is_valid_id(evo_id: String) -> bool:
	_ensure_init()
	return _by_id.has(evo_id)
