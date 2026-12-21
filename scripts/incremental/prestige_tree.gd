class_name PrestigeTree
extends RefCounted

## Milestone 7 Data-Driven 3-Branch Prestige Skill Tree (12 Nodes across Demolition,
## Automation, and Elemental branches). Pure RefCounted loader (zero Node deps).

const DATA_PATH: String = "res://data/prestige_tree.json"
const BRANCHES: PackedStringArray = ["demolition", "automation", "elemental"]

const _INT_KEYS: PackedStringArray = ["tier", "max_rank", "base_cost", "cost_step"]

static var _all_nodes: Array[Dictionary] = []
static var _by_id: Dictionary = {}
static var _by_branch: Dictionary = {}
static var _initialized: bool = false


static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_all_nodes = []
	_by_id = {}
	_by_branch = {}
	for b: String in BRANCHES:
		_by_branch[b] = [] as Array[Dictionary]

	var file: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("PrestigeTree: failed to open %s (err=%d)" % [DATA_PATH, FileAccess.get_open_error()])
		return
	var raw_text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_error("PrestigeTree: invalid JSON root in %s" % DATA_PATH)
		return
	var nodes_var: Variant = (parsed as Dictionary).get("nodes", null)
	if not (nodes_var is Array):
		push_error("PrestigeTree: missing 'nodes' array in %s" % DATA_PATH)
		return
	for item: Variant in nodes_var as Array:
		if item is Dictionary:
			_register_node(_hydrate_node(item as Dictionary))


static func _hydrate_node(raw: Dictionary) -> Dictionary:
	var node: Dictionary = raw.duplicate(false)
	node["id"] = str(node.get("id", "")).strip_edges()
	node["name"] = str(node.get("name", ""))
	node["branch"] = str(node.get("branch", "demolition")).strip_edges().to_lower()
	node["parent_id"] = str(node.get("parent_id", "")).strip_edges()
	node["desc"] = str(node.get("desc", ""))
	for key: String in _INT_KEYS:
		node[key] = int(node.get(key, 0))
	return node


static func _register_node(node: Dictionary) -> void:
	var id: String = str(node.get("id", ""))
	if id.is_empty():
		return
	var branch: String = str(node.get("branch", "demolition"))
	_all_nodes.append(node)
	_by_id[id] = node
	if not _by_branch.has(branch):
		_by_branch[branch] = [] as Array[Dictionary]
	var branch_list: Array[Dictionary] = _by_branch[branch]
	branch_list.append(node)


static func get_all_nodes() -> Array[Dictionary]:
	_ensure_init()
	return _all_nodes


static func get_branch_nodes(branch: String) -> Array[Dictionary]:
	_ensure_init()
	var key: String = branch.strip_edges().to_lower()
	if _by_branch.has(key):
		return _by_branch[key]
	return []


static func get_node(id: String) -> Dictionary:
	_ensure_init()
	if _by_id.has(id):
		return _by_id[id]
	return {}


static func get_node_cost(id: String, current_rank: int) -> int:
	_ensure_init()
	if not _by_id.has(id):
		return 0
	var node: Dictionary = _by_id[id] as Dictionary
	var max_rk: int = int(node.get("max_rank", 1))
	var rk: int = maxi(0, current_rank)
	if rk >= max_rk:
		return 0
	return maxi(1, int(node.get("base_cost", 1)) + int(node.get("cost_step", 0)) * rk)


static func get_total_invested_cost(id: String, current_rank: int) -> int:
	_ensure_init()
	if not _by_id.has(id):
		return 0
	var node: Dictionary = _by_id[id] as Dictionary
	var rk: int = clampi(current_rank, 0, int(node.get("max_rank", 1)))
	var total: int = 0
	var base_c: int = int(node.get("base_cost", 1))
	var step_c: int = int(node.get("cost_step", 0))
	for r: int in range(rk):
		total += maxi(1, base_c + step_c * r)
	return total


static func is_valid_id(id: String) -> bool:
	_ensure_init()
	return _by_id.has(id)
