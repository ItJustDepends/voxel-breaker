class_name BossController
extends RefCounted

## Milestone 6: Boss Megastructure Runtime Controller.
## Tracks destructible architectural components (columns, legs, ice shells, shield plates,
## turret pods), drives boss-specific mechanics (Frozen Leviathan ice regen, Clockwork
## Colossus timed weak-point exposure, Worldbreaker 3-phase transitions), and emits
## structured simulation events. Pure RefCounted (zero Node or rendering deps).

const COMPONENT_CHECK_INTERVAL: float = 0.15
const COMPONENT_BREAK_RATIO: float = 0.20
const ICE_REGEN_INTERVAL: float = 4.0
const ICE_REGEN_MAX_CELLS_PER_PULSE: int = 18
const CLOCKWORK_SHIELDED_SEC: float = 6.0
const CLOCKWORK_OPEN_SEC: float = 4.5

const DEFAULT_BOSS_META: Dictionary = {
	"iron_cathedral": {
		"name": "The Iron Cathedral",
		"subtitle": "Sovereign Vaulted Bastion",
		"mechanic": "Shatter all 4 load-bearing columns to collapse the vaulted nave!",
		"max_phases": 1,
	},
	"walking_foundry": {
		"name": "The Walking Foundry",
		"subtitle": "Mobile Smelter Dreadnought",
		"mechanic": "Sever all 4 industrial legs to drop the chassis and expose the furnace cores!",
		"max_phases": 1,
	},
	"frozen_leviathan": {
		"name": "The Frozen Leviathan",
		"subtitle": "Cryogenic Armor Citadel",
		"mechanic": "Ice armor regenerates unless kept burning — bring Fire to expose thermal reactors!",
		"max_phases": 1,
	},
	"clockwork_colossus": {
		"name": "The Clockwork Colossus",
		"subtitle": "Shielded Gearwork Automaton",
		"mechanic": "Time heavy strikes during rotating Weak-Point Windows (or shatter its shield plates)!",
		"max_phases": 1,
	},
	"worldbreaker": {
		"name": "The Worldbreaker",
		"subtitle": "Tri-Phase Orbital Megastructure",
		"mechanic": "3-Phase Siege: break detachable turret pods & drive integrity down to drop core shields!",
		"max_phases": 3,
	},
}

var _active: bool = false
var _boss_id: String = ""
var boss_id: String:
	get:
		return _boss_id
var _boss_name: String = ""
var _subtitle: String = ""
var _mechanic: String = ""
var _phase: int = 1
var _max_phases: int = 1
var _integrity_pct: float = 1.0
var _weak_point_open: bool = false
var _weak_point_timer: float = 0.0
var _ice_regen_timer: float = 0.0
var _comp_check_timer: float = 0.0
var _elapsed_sec: float = 0.0
var _components: Array[Dictionary] = []
var _ice_shell_cells: Array[Vector3i] = []
var _ice_shell_scanned: bool = false
var _grid_origin: Vector3 = VoxelTypes.GRID_ORIGIN
var _grid_voxel_size: float = VoxelTypes.GRID_VOXEL_SIZE


func setup_boss(boss_data: Dictionary) -> void:
	clear()
	var bid: String = str(boss_data.get("boss_id", "")).strip_edges()
	if bid.is_empty():
		return
	_active = true
	_boss_id = bid

	var fallback: Dictionary = DEFAULT_BOSS_META.get(bid, {})
	var info_v: Variant = boss_data.get("boss_info", {})
	var info: Dictionary = (info_v as Dictionary) if info_v is Dictionary else {}
	var meta_v: Variant = boss_data.get("meta", null)
	var meta_title: String = ""
	if meta_v is VoxelTypes.StageMetadata:
		meta_title = (meta_v as VoxelTypes.StageMetadata).name
	elif meta_v is Dictionary:
		meta_title = str((meta_v as Dictionary).get("name", (meta_v as Dictionary).get("title", "")))

	_boss_name = str(info.get("name", boss_data.get("boss_name", fallback.get("name", meta_title if not meta_title.is_empty() else bid))))
	_subtitle = str(info.get("subtitle", boss_data.get("subtitle", fallback.get("subtitle", "Boss Megastructure"))))
	_mechanic = str(info.get("mechanic", boss_data.get("mechanic", fallback.get("mechanic", ""))))
	_max_phases = maxi(1, int(info.get("max_phases", boss_data.get("max_phases", fallback.get("max_phases", 1)))))
	_phase = 1
	_integrity_pct = 1.0
	_weak_point_open = (bid != "clockwork_colossus")
	_weak_point_timer = 0.0
	_ice_regen_timer = 0.0
	_comp_check_timer = COMPONENT_CHECK_INTERVAL
	_elapsed_sec = 0.0

	var comps_v: Variant = boss_data.get("components", [])
	if comps_v is Array:
		for item: Variant in (comps_v as Array):
			if not (item is Dictionary):
				continue
			var src: Dictionary = item as Dictionary
			var bmin: Vector3i = src.get("bounds_min", Vector3i.ZERO) as Vector3i
			var bmax: Vector3i = src.get("bounds_max", Vector3i.ZERO) as Vector3i
			var init_v: int = maxi(0, int(src.get("initial_voxels", 0)))
			_components.append({
				"name": str(src.get("name", "Component")),
				"type": str(src.get("type", "component")),
				"bounds_min": Vector3i(mini(bmin.x, bmax.x), mini(bmin.y, bmax.y), mini(bmin.z, bmax.z)),
				"bounds_max": Vector3i(maxi(bmin.x, bmax.x), maxi(bmin.y, bmax.y), maxi(bmin.z, bmax.z)),
				"initial_voxels": init_v,
				"current_voxels": init_v,
				"broken": false,
			})


func clear() -> void:
	_active = false
	_boss_id = ""
	_boss_name = ""
	_subtitle = ""
	_mechanic = ""
	_phase = 1
	_max_phases = 1
	_integrity_pct = 1.0
	_weak_point_open = false
	_weak_point_timer = 0.0
	_ice_regen_timer = 0.0
	_comp_check_timer = 0.0
	_elapsed_sec = 0.0
	_components.clear()
	_ice_shell_cells.clear()
	_ice_shell_scanned = false
	_grid_origin = VoxelTypes.GRID_ORIGIN
	_grid_voxel_size = VoxelTypes.GRID_VOXEL_SIZE


func is_active() -> bool:
	return _active


func step(grid: VoxelGrid, dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not _active or grid == null or dt <= 0.0:
		return events

	_elapsed_sec += dt
	_grid_origin = grid.origin
	_grid_voxel_size = grid.voxel_size
	_integrity_pct = grid.get_structural_integrity()

	_comp_check_timer += dt
	if _comp_check_timer >= COMPONENT_CHECK_INTERVAL:
		_comp_check_timer = 0.0
		_check_components(grid, events)

	if _boss_id == "frozen_leviathan":
		_step_frozen_leviathan(grid, dt, events)
	elif _boss_id == "clockwork_colossus":
		_step_clockwork_colossus(dt, events)
	elif _boss_id == "worldbreaker":
		_step_worldbreaker(grid, events)

	return events


func _check_components(grid: VoxelGrid, events: Array[Dictionary]) -> void:
	var total: int = _components.size()
	if total == 0:
		return
	var newly_broken: Array[Dictionary] = []
	var intact_now: int = 0
	for i: int in range(total):
		var comp: Dictionary = _components[i]
		if bool(comp["broken"]):
			continue
		var count: int = _count_solid_in_bounds(grid, comp["bounds_min"] as Vector3i, comp["bounds_max"] as Vector3i)
		var init_v: int = int(comp["initial_voxels"])
		if init_v <= 0 and count > 0:
			init_v = count
			comp["initial_voxels"] = init_v
		comp["current_voxels"] = count
		var threshold: int = int(floor(float(init_v) * COMPONENT_BREAK_RATIO))
		if init_v > 0 and count <= threshold:
			comp["broken"] = true
			newly_broken.append(comp)
		else:
			intact_now += 1

	for comp: Dictionary in newly_broken:
		var bmin: Vector3i = comp["bounds_min"] as Vector3i
		var bmax: Vector3i = comp["bounds_max"] as Vector3i
		var center_cell: Vector3i = Vector3i((bmin.x + bmax.x) / 2, (bmin.y + bmax.y) / 2, (bmin.z + bmax.z) / 2)
		events.append({
			"type": "boss_component_broken",
			"boss_id": _boss_id,
			"component_name": str(comp["name"]),
			"component_type": str(comp["type"]),
			"world_pos": grid.cell_to_world_center(center_cell),
			"components_intact": intact_now,
			"components_total": total,
		})


func _count_solid_in_bounds(grid: VoxelGrid, bmin: Vector3i, bmax: Vector3i) -> int:
	var x0: int = clampi(bmin.x, 0, grid.width - 1)
	var x1: int = clampi(bmax.x, 0, grid.width - 1)
	var y0: int = clampi(bmin.y, 0, grid.height - 1)
	var y1: int = clampi(bmax.y, 0, grid.height - 1)
	var z0: int = clampi(bmin.z, 0, grid.depth - 1)
	var z1: int = clampi(bmax.z, 0, grid.depth - 1)
	var solid: int = 0
	for z: int in range(z0, z1 + 1):
		for y: int in range(y0, y1 + 1):
			for x: int in range(x0, x1 + 1):
				var i: int = grid.idx(x, y, z)
				if grid.materials[i] != 0 and (grid.flags[i] & VoxelGrid.FLAG_TERRAIN) == 0:
					solid += 1
	return solid


func _step_frozen_leviathan(grid: VoxelGrid, dt: float, events: Array[Dictionary]) -> void:
	if not _ice_shell_scanned:
		_ice_shell_scanned = true
		_scan_ice_shell_cells(grid)
	if _ice_shell_cells.is_empty():
		return
	_ice_regen_timer += dt
	if _ice_regen_timer < ICE_REGEN_INTERVAL:
		return
	_ice_regen_timer = 0.0
	var restored: int = 0
	for cell: Vector3i in _ice_shell_cells:
		if restored >= ICE_REGEN_MAX_CELLS_PER_PULSE:
			break
		if not grid.in_bounds(cell.x, cell.y, cell.z):
			continue
		var i: int = grid.idx(cell.x, cell.y, cell.z)
		if grid.materials[i] != 0:
			continue
		if _has_burning_neighbor(grid, cell):
			continue
		grid.set_voxel(cell.x, cell.y, cell.z, VoxelPalettes.MAT_ICE_ARMOR)
		restored += 1
	if restored > 0:
		events.append({
			"type": "boss_ice_regen",
			"boss_id": _boss_id,
			"cells_restored": restored,
		})


func _scan_ice_shell_cells(grid: VoxelGrid) -> void:
	_ice_shell_cells.clear()
	for z: int in range(grid.depth):
		for y: int in range(1, grid.height):
			for x: int in range(grid.width):
				if grid.materials[grid.idx(x, y, z)] == VoxelPalettes.MAT_ICE_ARMOR:
					_ice_shell_cells.append(Vector3i(x, y, z))


func _has_burning_neighbor(grid: VoxelGrid, cell: Vector3i) -> bool:
	for dir: Vector3i in VoxelGrid.CARDINAL_DIRS:
		var nx: int = cell.x + dir.x
		var ny: int = cell.y + dir.y
		var nz: int = cell.z + dir.z
		if not grid.in_bounds(nx, ny, nz):
			continue
		var ni: int = grid.idx(nx, ny, nz)
		if grid.elem_status[ni] == VoxelTypes.ElemStatus.BURNING:
			return true
	return false


func _step_clockwork_colossus(dt: float, events: Array[Dictionary]) -> void:
	var intact_comps: int = _count_intact_components()
	if _components.size() > 0 and intact_comps == 0:
		if not _weak_point_open:
			_weak_point_open = true
			events.append({
				"type": "boss_weak_point_changed",
				"boss_id": _boss_id,
				"open": true,
			})
		return

	_weak_point_timer += dt
	var limit: float = CLOCKWORK_OPEN_SEC if _weak_point_open else CLOCKWORK_SHIELDED_SEC
	if _weak_point_timer >= limit:
		_weak_point_timer -= limit
		_weak_point_open = not _weak_point_open
		events.append({
			"type": "boss_weak_point_changed",
			"boss_id": _boss_id,
			"open": _weak_point_open,
		})


func _step_worldbreaker(grid: VoxelGrid, events: Array[Dictionary]) -> void:
	if _phase >= _max_phases:
		return
	var intact_comps: int = _count_intact_components()
	var total_comps: int = _components.size()
	var next_phase: int = _phase
	if _phase == 1 and (_integrity_pct <= 0.68 or (total_comps >= 2 and intact_comps <= total_comps / 2)):
		next_phase = 2
	elif _phase == 2 and (_integrity_pct <= 0.35 or (total_comps > 0 and intact_comps == 0)):
		next_phase = 3
	if next_phase == _phase:
		return
	_phase = next_phase
	if _phase >= 3:
		_drop_shielded_flags(grid)
	events.append({
		"type": "boss_phase_shift",
		"boss_id": _boss_id,
		"phase": _phase,
		"max_phases": _max_phases,
		"integrity_pct": _integrity_pct,
	})


func _drop_shielded_flags(grid: VoxelGrid) -> void:
	var changed: bool = false
	for i: int in range(grid.flags.size()):
		if (grid.flags[i] & VoxelGrid.FLAG_SHIELDED) != 0:
			grid.flags[i] = grid.flags[i] & (~VoxelGrid.FLAG_SHIELDED)
			changed = true
	if changed:
		grid.dirty_chunks.fill(1)


func _count_intact_components() -> int:
	var intact: int = 0
	for comp: Dictionary in _components:
		if not bool(comp["broken"]):
			intact += 1
	return intact


func get_damage_mult_for_hit(pos: Vector3) -> float:
	if not _active:
		return 1.0
	if _boss_id == "clockwork_colossus":
		if _weak_point_open:
			return 2.25
		# Direct strikes on intact shield plates stay at 1.0x so players can break them open
		if _point_near_intact_component(pos):
			return 1.0
		return 0.45
	if _boss_id == "iron_cathedral" or _boss_id == "walking_foundry":
		if _components.size() > 0 and _count_intact_components() == 0:
			return 1.35
		if _point_near_intact_component(pos):
			return 1.25
		return 1.0
	if _boss_id == "worldbreaker":
		return 1.0 + 0.15 * float(_phase - 1)
	return 1.0


func _point_near_intact_component(pos: Vector3) -> bool:
	var vs: float = _grid_voxel_size
	for comp: Dictionary in _components:
		if bool(comp["broken"]):
			continue
		var bmin: Vector3i = comp["bounds_min"] as Vector3i
		var bmax: Vector3i = comp["bounds_max"] as Vector3i
		var wmin: Vector3 = _grid_origin + Vector3(float(bmin.x), float(bmin.y), float(bmin.z)) * vs
		var wmax: Vector3 = _grid_origin + Vector3(float(bmax.x + 1), float(bmax.y + 1), float(bmax.z + 1)) * vs
		if (
			pos.x >= wmin.x - 1.5 and pos.x <= wmax.x + 1.5
			and pos.y >= wmin.y - 1.5 and pos.y <= wmax.y + 1.5
			and pos.z >= wmin.z - 1.5 and pos.z <= wmax.z + 1.5
		):
			return true
	return false


func get_ui_snapshot() -> Dictionary:
	return {
		"active": _active,
		"boss_id": _boss_id,
		"boss_name": _boss_name,
		"subtitle": _subtitle,
		"mechanic": _mechanic,
		"phase": _phase,
		"max_phases": _max_phases,
		"integrity_pct": _integrity_pct,
		"weak_point_open": _weak_point_open,
		"components_intact": _count_intact_components(),
		"components_total": _components.size(),
		"elapsed_sec": _elapsed_sec,
	}
