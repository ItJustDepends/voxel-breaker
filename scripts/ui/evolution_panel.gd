class_name EvolutionPanel
extends CanvasLayer

## Non-pausing Milestone 5 & 12 Projectile Evolution Trees overlay (F7 / Workshop EVOLVE button).
## Displays all 6 Element Trees (Standard, dual-branch Fire, Frost, Lightning, Poison, Void) with
## parent->child progression, tier badges, stat deltas, atomic Unlock, and Equip toggle.
## Crisp at 1280x800; every function <= 150 lines; zero per-frame Node/StyleBox allocations.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

signal evolution_unlock_requested(evo_id: String)
signal evolution_select_requested(evo_id: String)
signal closed

const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_MUTED := Color(0.65, 0.75, 0.88, 1.0)
const COL_LOCKED := Color(0.45, 0.52, 0.64, 0.9)

const TREE_ICONS: Dictionary = {
	0: "ball_standard",
	1: "ball_fire",
	2: "ball_frost",
	3: "ball_lightning",
	4: "poison",
	5: "void",
}

var _open: bool = false
var _active_elem: int = 1
var _last_econ: EconomyStateScript = null
var _refresh_accum: float = 0.0

var _root: Control
var _panel: PanelContainer
var _cur_lbl: Label
var _active_evo_lbl: Label
var _tab_btns: Dictionary = {} # elem_id -> Button
var _tree_hosts: Dictionary = {} # elem_id -> Control
var _node_cards: Dictionary = {} # evo_id -> Dictionary

var _sb_card_locked: StyleBoxFlat
var _sb_card_avail: StyleBoxFlat
var _sb_card_owned: StyleBoxFlat
var _sb_card_active: StyleBoxFlat
var _sb_tab_on: StyleBoxFlat
var _sb_tab_off: StyleBoxFlat
var _sb_btn_unlock: StyleBoxFlat
var _sb_btn_equip: StyleBoxFlat
var _sb_btn_active: StyleBoxFlat
var _sb_btn_locked: StyleBoxFlat


func _ready() -> void:
	layer = 17
	_build_styles()
	_build_ui()
	_root.visible = false


func _process(delta: float) -> void:
	if not _open or _last_econ == null:
		return
	_refresh_accum += delta
	if _refresh_accum >= 0.25:
		_refresh_accum = 0.0
		refresh(_last_econ)


func is_open() -> bool:
	return _open


func toggle(econ: EconomyStateScript = null) -> void:
	if _open:
		close_panel()
	else:
		open_panel(econ)


func open_panel(econ: EconomyStateScript = null) -> void:
	_open = true
	if econ != null:
		_last_econ = econ
	if _root != null:
		_root.visible = true
	_refresh_accum = 0.0
	if _last_econ != null:
		refresh(_last_econ)


func close_panel() -> void:
	if not _open:
		return
	_open = false
	if _root != null:
		_root.visible = false
	closed.emit()


func select_tree(elem_id: int) -> void:
	if not _tree_hosts.has(elem_id):
		return
	_active_elem = elem_id
	for eid: int in _tree_hosts.keys():
		(_tree_hosts[eid] as Control).visible = (eid == _active_elem)
		var tb: Button = _tab_btns[eid]
		tb.add_theme_stylebox_override("normal", _sb_tab_on if eid == _active_elem else _sb_tab_off)
		tb.add_theme_color_override("font_color", Club.GOLD if eid == _active_elem else Club.MUTED)
	if _last_econ != null:
		refresh(_last_econ)


func refresh(econ: EconomyStateScript) -> void:
	if econ == null or _panel == null:
		return
	_last_econ = econ
	_cur_lbl.text = "SCRAP %s   ·   ESSENCE %s   ·   SHARDS %d" % [
		BigNumScript.fmt(econ.scrap),
		BigNumScript.fmt(econ.essence),
		econ.core_shards,
	]
	var active_id: String = econ.get_active_evolution_id(_active_elem)
	var tree_name: String = str(ProjectileEvolutionScript.TREE_NAMES.get(_active_elem, "Element"))
	if active_id.is_empty():
		_active_evo_lbl.text = "%s Active: Base Form (No Evolution Equipped)" % tree_name
		_active_evo_lbl.add_theme_color_override("font_color", COL_MUTED)
	else:
		var spec: Dictionary = ProjectileEvolutionScript.get_node(active_id)
		_active_evo_lbl.text = "%s Active: ★ %s (Tier %d · DMG %.2fx · CRATER %.2fx)" % [
			tree_name,
			str(spec.get("name", active_id)),
			int(spec.get("tier", 1)),
			float(spec.get("dmg_mult", 1.0)),
			float(spec.get("crater_mult", 1.0)),
		]
		_active_evo_lbl.add_theme_color_override("font_color", COL_GOLD)

	for node_def: Dictionary in ProjectileEvolutionScript.get_all_nodes():
		var evo_id: String = str(node_def.get("id", ""))
		if not _node_cards.has(evo_id):
			continue
		_refresh_node_card(econ, node_def, _node_cards[evo_id] as Dictionary)


func _refresh_node_card(econ: EconomyStateScript, node_def: Dictionary, ref: Dictionary) -> void:
	var evo_id: String = str(node_def.get("id", ""))
	var elem_id: int = int(node_def.get("element", 0))
	var parent_id: String = str(node_def.get("parent_id", ""))
	var unlocked: bool = econ.is_evolution_unlocked(evo_id)
	var active_id: String = econ.get_active_evolution_id(elem_id)
	var is_active: bool = (unlocked and active_id == evo_id)
	var can_buy: bool = (not unlocked and econ.can_unlock_evolution(evo_id))
	var parent_ok: bool = parent_id.is_empty() or econ.is_evolution_unlocked(parent_id)

	var card: PanelContainer = ref["panel"]
	var btn: Button = ref["btn"]
	var cost_lbl: Label = ref["cost_lbl"]

	if is_active:
		card.add_theme_stylebox_override("panel", _sb_card_active)
		cost_lbl.text = "EQUIPPED FOR %s" % str(ProjectileEvolutionScript.TREE_NAMES.get(elem_id, "")).to_upper()
		cost_lbl.add_theme_color_override("font_color", COL_GOLD)
		btn.text = "EQUIPPED"
		btn.disabled = true
		btn.add_theme_stylebox_override("normal", _sb_btn_active)
		btn.add_theme_stylebox_override("disabled", _sb_btn_active)
	elif unlocked:
		card.add_theme_stylebox_override("panel", _sb_card_owned)
		cost_lbl.text = "UNLOCKED · READY TO EQUIP"
		cost_lbl.add_theme_color_override("font_color", COL_CYAN)
		btn.text = "EQUIP"
		btn.disabled = false
		btn.add_theme_stylebox_override("normal", _sb_btn_equip)
	else:
		cost_lbl.text = _format_cost(node_def)
		cost_lbl.add_theme_color_override("font_color", COL_GREEN if can_buy else COL_MUTED)
		if not parent_ok:
			var p_name: String = str(ProjectileEvolutionScript.get_node(parent_id).get("name", parent_id))
			card.add_theme_stylebox_override("panel", _sb_card_locked)
			btn.text = "REQUIRES %s" % p_name.to_upper()
			btn.disabled = true
			btn.add_theme_stylebox_override("normal", _sb_btn_locked)
			btn.add_theme_stylebox_override("disabled", _sb_btn_locked)
		elif can_buy:
			card.add_theme_stylebox_override("panel", _sb_card_avail)
			btn.text = "UNLOCK EVOLUTION"
			btn.disabled = false
			btn.add_theme_stylebox_override("normal", _sb_btn_unlock)
		else:
			card.add_theme_stylebox_override("panel", _sb_card_locked)
			btn.text = "LOCKED · NEED CURRENCY"
			btn.disabled = true
			btn.add_theme_stylebox_override("normal", _sb_btn_locked)
			btn.add_theme_stylebox_override("disabled", _sb_btn_locked)


func _on_node_button_pressed(evo_id: String) -> void:
	if _last_econ == null:
		return
	if _last_econ.is_evolution_unlocked(evo_id):
		evolution_select_requested.emit(evo_id)
	else:
		evolution_unlock_requested.emit(evo_id)


func _build_styles() -> void:
	_sb_card_locked = Club.box(Color(0.06, 0.08, 0.14, 0.92), Color(0.22, 0.28, 0.40, 0.7), 10, 8, 1)
	_sb_card_avail = Club.box(Color(0.05, 0.17, 0.12, 0.96), COL_GREEN, 10, 8, 2)
	_sb_card_owned = Club.box(Color(0.06, 0.14, 0.24, 0.96), COL_CYAN, 10, 8, 2)
	_sb_card_active = Club.box(Color(0.18, 0.13, 0.04, 0.98), COL_GOLD, 10, 8, 2)
	_sb_tab_on = Club.box(Club.PANEL, Club.GOLD, 10, 6, 2)
	_sb_tab_off = Club.box(Club.NAVY, Club.LINE, 10, 6, 1)
	_sb_btn_unlock = Club.box(Color(0.08, 0.34, 0.18, 0.98), COL_GREEN, 8, 5, 2)
	_sb_btn_equip = Club.box(Color(0.08, 0.22, 0.36, 0.98), COL_CYAN, 8, 5, 2)
	_sb_btn_active = Club.box(Color(0.32, 0.22, 0.04, 0.98), COL_GOLD, 8, 5, 2)
	_sb_btn_locked = Club.box(Color(0.10, 0.12, 0.18, 0.90), COL_LOCKED, 8, 5, 1)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "EvolutionPanelRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(1020, 0)
	_panel.add_theme_stylebox_override("panel", Club.box(Club.NAVY, Club.GOLD, 18, 14, 2))
	center.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_panel.add_child(v)

	_build_header(v)
	_build_tree_tabs(v)
	_build_tree_views(v)
	select_tree(1)


func _build_header(parent: VBoxContainer) -> void:
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	parent.add_child(hdr)

	var icon := TextureRect.new()
	icon.texture = IconFactoryScript.get_icon("ball_meteor")
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(28, 28)
	hdr.add_child(icon)

	var title_v := VBoxContainer.new()
	title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_v.add_theme_constant_override("separation", 2)
	hdr.add_child(title_v)
	title_v.add_child(Club.label("PROJECTILE EVOLUTION TREES  ·  6 ELEMENTS", 19, Club.GOLD))
	_cur_lbl = Club.label("SCRAP 0   ·   ESSENCE 0   ·   SHARDS 0", 12, COL_CYAN)
	title_v.add_child(_cur_lbl)

	var close_btn := Club.button("Close [F7]", Vector2(110, 36), 13)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(close_panel)
	hdr.add_child(close_btn)


func _build_tree_tabs(parent: VBoxContainer) -> void:
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	parent.add_child(tab_row)
	_tab_btns.clear()
	for eid: int in ProjectileEvolutionScript.ELEMENT_TREES:
		var tname: String = str(ProjectileEvolutionScript.TREE_NAMES.get(eid, "Tree"))
		var caption: String = "%s (Dual)" % tname if eid == 1 else tname
		var tb := Club.button(caption, Vector2(0, 36), 13)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.focus_mode = Control.FOCUS_NONE
		tb.icon = IconFactoryScript.get_icon(str(TREE_ICONS.get(eid, "ball_standard")))
		tb.expand_icon = true
		tb.add_theme_constant_override("icon_max_width", 20)
		tb.pressed.connect(select_tree.bind(eid))
		tab_row.add_child(tb)
		_tab_btns[eid] = tb

	_active_evo_lbl = Club.label("Active: Base Form", 13, COL_GOLD)
	parent.add_child(_active_evo_lbl)


func _build_tree_views(parent: VBoxContainer) -> void:
	_tree_hosts.clear()
	_node_cards.clear()
	for eid: int in ProjectileEvolutionScript.ELEMENT_TREES:
		var host := VBoxContainer.new()
		host.add_theme_constant_override("separation", 10)
		host.visible = false
		parent.add_child(host)
		_tree_hosts[eid] = host

		var nodes: Array[Dictionary] = ProjectileEvolutionScript.get_tree_nodes(eid)
		var branches: Dictionary = {} # branch_str -> Array[Dictionary]
		for nd: Dictionary in nodes:
			var b: String = str(nd.get("branch", "A"))
			if not branches.has(b):
				branches[b] = [] as Array[Dictionary]
			(branches[b] as Array[Dictionary]).append(nd)

		var branch_keys: Array = branches.keys()
		branch_keys.sort()
		for bk: Variant in branch_keys:
			var b_str: String = str(bk)
			var b_nodes: Array[Dictionary] = branches[b_str]
			b_nodes.sort_custom(func(a: Dictionary, b_d: Dictionary) -> bool: return int(a.get("tier", 0)) < int(b_d.get("tier", 0)))
			if branch_keys.size() > 1:
				var b_title: String = "BRANCH A · THERMAL SPREAD" if b_str == "A" else "BRANCH B · BLAST & CLUSTER"
				host.add_child(Club.label(b_title, 12, Club.GOLD))
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			host.add_child(row)
			for i: int in range(b_nodes.size()):
				if i > 0:
					var arrow := Club.label("→", 22, Club.GOLD)
					arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
					row.add_child(arrow)
				row.add_child(_build_node_card(b_nodes[i]))


func _build_node_card(node_def: Dictionary) -> PanelContainer:
	var evo_id: String = str(node_def.get("id", ""))
	var tier: int = int(node_def.get("tier", 1))
	var core_col: Color = node_def.get("core_color", COL_GOLD) as Color

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(288, 178)
	card.add_theme_stylebox_override("panel", _sb_card_locked)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	card.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	v.add_child(top)
	var swatch := ColorRect.new()
	swatch.custom_minimum_size = Vector2(14, 14)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.color = core_col
	top.add_child(swatch)
	var name_l := Club.label(str(node_def.get("name", evo_id)), 15, Club.PAPER)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_l)
	top.add_child(Club.label("T%d" % tier, 13, Club.GOLD))

	var stats_txt := "DMG %.2fx  ·  CRATER %.2fx  ·  SIZE %.2fx" % [
		float(node_def.get("dmg_mult", 1.0)),
		float(node_def.get("crater_mult", 1.0)),
		float(node_def.get("scale_mult", 1.0)),
	]
	v.add_child(Club.label(stats_txt, 11, COL_CYAN))

	var desc_l := Club.label(str(node_def.get("desc", "")), 11, Club.MUTED)
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(desc_l)

	var cost_lbl := Club.label(_format_cost(node_def), 11, COL_MUTED)
	v.add_child(cost_lbl)

	var btn := Button.new()
	btn.text = "UNLOCK EVOLUTION"
	btn.custom_minimum_size = Vector2(0, 32)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 12)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.pressed.connect(_on_node_button_pressed.bind(evo_id))
	v.add_child(btn)

	_node_cards[evo_id] = {"panel": card, "btn": btn, "cost_lbl": cost_lbl}
	return card


static func _format_cost(node_def: Dictionary) -> String:
	var parts := PackedStringArray()
	var sc: float = float(node_def.get("cost_scrap", 0.0))
	var es: float = float(node_def.get("cost_essence", 0.0))
	var sh: int = int(node_def.get("cost_shards", 0))
	if sc > 0.0:
		parts.append("%s SCR" % BigNumScript.fmt(sc))
	if es > 0.0:
		parts.append("%s ESS" % BigNumScript.fmt(es))
	if sh > 0:
		parts.append("%d SHD" % sh)
	return "Cost: " + (" + ".join(parts) if not parts.is_empty() else "FREE")
