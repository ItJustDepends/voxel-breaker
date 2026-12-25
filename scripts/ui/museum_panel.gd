class_name MuseumPanel
extends CanvasLayer

## Non-pausing Milestone 8, 10 & F6 Equipment, Trophy Museum, .vox Workshop & Roster overlay (F9).
## Sub-tab 0: 5-Slot Equipment loadout (Bat/Gloves/Helmet/Boots/Backpack) with 1-click Equip/Unequip.
## Sub-tab 1: Trophy Clubhouse Museum (Completion %, Projectiles, Reactions, Bosses, Materials, Gear, Trails, Records).
## Sub-tab 2: Custom .vox Stage Workshop (Play Sample .vox, local/Steam Workshop list, Material-Tag Legend).
## Sub-tab 3: Playable Character & Weapon Archetype Roster (Slugger, Bulldozer, Ace, Alchemist).
## Crisp at 1280x800; every function <= 150 lines; zero dynamic dispatch.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const EquipmentSystemScript := preload("res://scripts/incremental/equipment_system.gd")
const CharacterSystemScript := preload("res://scripts/incremental/character_system.gd")
const ProjectileSynergyScript := preload("res://scripts/sim/projectile_synergy_system.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

signal equip_item_requested(item_id: String)
signal unequip_slot_requested(slot: String)
signal play_sample_vox_requested
signal play_custom_vox_path_requested(path: String)
signal open_stage_editor_requested
signal batting_cage_requested
signal preset_save_requested(slot_idx: int)
signal preset_load_requested(slot_idx: int)
signal character_unlock_requested(char_id: String)
signal character_select_requested(char_id: String)
signal crew_favorite_toggled(emp_id: String)
signal closed

const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_MUTED := Color(0.65, 0.75, 0.88, 1.0)
const COL_LOCKED := Color(0.45, 0.52, 0.64, 0.9)

const SLOT_TITLES: Dictionary = {
	"bat": "BAT",
	"gloves": "GLOVES",
	"helmet": "HELMET",
	"boots": "BOOTS",
	"backpack": "BACKPACK",
}

var _open: bool = false
var _active_subtab: int = 0
var _last_econ: EconomyStateScript = null
var _workshop_entries: Array[Dictionary] = []

var _root: Control
var _panel: PanelContainer
var _pct_lbl: Label
var _subtab_btns: Array[Button] = []
var _pages: Array[Control] = []

# Sub-tab 0: Equipment refs
var _slot_rows: Dictionary = {} # slot -> {"active_lbl": Label, "desc_lbl": Label, "unequip_btn": Button, "item_btns": Dictionary}
var _preset_slots: Array[Dictionary] = [] # [{"lbl": Label, "save_btn": Button, "load_btn": Button}]

# Sub-tab 1: Museum refs
var _museum_pct_lbl: Label
var _museum_bar_fill: ColorRect
var _museum_cards: Dictionary = {} # key -> {"val": Label, "sub": Label}
var _records_lbl: Label

# Sub-tab 2: Workshop refs
var _ws_list_box: VBoxContainer
var _ws_empty_lbl: Label
var _ws_status_lbl: Label

# Sub-tab 3: Roster refs
var _char_cards: Dictionary = {} # char_id -> {"status_lbl": Label, "req_lbl": Label, "action_btn": Button}
var _roster_relics_lbl: Label

# Sub-tab 4: Synergies Codex refs
var _synergy_hdr_lbl: Label
var _synergy_cards: Dictionary = {} # synergy_id -> {"card", "title", "recipe", "desc", "count", "spec", "sb_found"}

# Sub-tab 5: Veterans Roster refs
var _vet_hdr_lbl: Label
var _vet_grid: GridContainer
var _vet_empty_lbl: Label

var _sb_tab_on: StyleBoxFlat
var _sb_tab_off: StyleBoxFlat
var _sb_btn_equip: StyleBoxFlat
var _sb_btn_active: StyleBoxFlat
var _sb_btn_locked: StyleBoxFlat
var _sb_syn_locked: StyleBoxFlat


func _ready() -> void:
	layer = 19
	_build_styles()
	_build_ui()
	_root.visible = false


func is_open() -> bool:
	return _open


func toggle(econ: EconomyStateScript = null, workshop_entries: Array[Dictionary] = []) -> void:
	if _open:
		close_panel()
	else:
		open_panel(econ, -1, workshop_entries)


func open_panel(econ: EconomyStateScript = null, tab_idx: int = -1, workshop_entries: Array[Dictionary] = []) -> void:
	_open = true
	if econ != null:
		_last_econ = econ
	_workshop_entries = workshop_entries
	if tab_idx >= 0 and tab_idx <= 5:
		select_subtab(tab_idx)
	if _root != null:
		_root.visible = true
	if _last_econ != null:
		refresh(_last_econ, _workshop_entries)
	else:
		_refresh_workshop_list()


func close_panel() -> void:
	if not _open:
		return
	_open = false
	if _root != null:
		_root.visible = false
	closed.emit()


func select_subtab(idx: int) -> void:
	_active_subtab = clampi(idx, 0, 5)
	for i: int in range(_pages.size()):
		_pages[i].visible = (i == _active_subtab)
	for i: int in range(_subtab_btns.size()):
		var on: bool = (i == _active_subtab)
		_subtab_btns[i].add_theme_stylebox_override("normal", _sb_tab_on if on else _sb_tab_off)
		_subtab_btns[i].add_theme_color_override("font_color", Club.GOLD if on else Club.MUTED)
	if _last_econ != null:
		refresh(_last_econ, _workshop_entries)


func set_workshop_status(ok: bool, msg: String) -> void:
	if _ws_status_lbl == null:
		return
	_ws_status_lbl.text = msg
	_ws_status_lbl.add_theme_color_override("font_color", COL_GREEN if ok else Color(1.0, 0.42, 0.36))


func refresh(econ: EconomyStateScript, workshop_entries: Array[Dictionary] = []) -> void:
	if econ == null or _panel == null:
		return
	_last_econ = econ
	if not workshop_entries.is_empty():
		_workshop_entries = workshop_entries
	_refresh_equipment(econ)
	_refresh_museum(econ)
	_refresh_workshop_list()
	_refresh_roster(econ)
	_refresh_synergies(econ)
	_refresh_veterans(econ)


func _refresh_equipment(econ: EconomyStateScript) -> void:
	var presets_v: Variant = econ.get("build_presets") if "build_presets" in econ else []
	var presets: Array = presets_v as Array if presets_v is Array else []
	for i: int in range(_preset_slots.size()):
		var p_ref: Dictionary = _preset_slots[i]
		var plbl: Label = p_ref["lbl"]
		var lbtn: Button = p_ref["load_btn"]
		var pdata: Dictionary = presets[i] as Dictionary if (i < presets.size() and presets[i] is Dictionary) else {}
		var has_saved: bool = not pdata.is_empty() and bool(pdata.get("saved", not str(pdata.get("character_id", "")).is_empty()))
		var tag: String = str(pdata.get("label", "P%d" % (i + 1))) if has_saved else ("P%d (Empty)" % (i + 1))
		plbl.text = tag
		plbl.add_theme_color_override("font_color", COL_GOLD if has_saved else COL_MUTED)
		lbtn.disabled = not has_saved
	for slot: String in EquipmentSystemScript.SLOTS:
		if not _slot_rows.has(slot):
			continue
		var ref: Dictionary = _slot_rows[slot]
		var eq_id: String = econ.get_equipped_item(slot)
		var active_lbl: Label = ref["active_lbl"]
		var desc_lbl: Label = ref["desc_lbl"]
		var uneq_btn: Button = ref["unequip_btn"]
		if eq_id.is_empty():
			active_lbl.text = "EMPTY SLOT"
			active_lbl.add_theme_color_override("font_color", COL_MUTED)
			desc_lbl.text = "Defeat Bosses or clear milestones to unlock gear for this slot."
			uneq_btn.disabled = true
		else:
			var item: Dictionary = EquipmentSystemScript.get_item(eq_id)
			var is_leg: bool = (str(item.get("rarity", "rare")) == "legendary")
			active_lbl.text = "%s · %s" % ["★ LEGENDARY" if is_leg else "RARE", str(item.get("name", eq_id))]
			active_lbl.add_theme_color_override("font_color", COL_GOLD if is_leg else COL_CYAN)
			desc_lbl.text = str(item.get("desc", ""))
			uneq_btn.disabled = false

		var item_btns: Dictionary = ref["item_btns"]
		for item_id: String in item_btns.keys():
			var b: Button = item_btns[item_id]
			var owned: bool = econ.equipment_owned.has(item_id)
			var equipped: bool = (eq_id == item_id)
			var it: Dictionary = EquipmentSystemScript.get_item(item_id)
			var nm: String = str(it.get("name", item_id))
			if equipped:
				b.text = "★ %s" % nm
				b.disabled = true
				b.add_theme_stylebox_override("normal", _sb_btn_active)
				b.add_theme_stylebox_override("disabled", _sb_btn_active)
			elif owned:
				b.text = "Equip: %s" % nm
				b.disabled = false
				b.add_theme_stylebox_override("normal", _sb_btn_equip)
			else:
				b.text = "Locked: %s" % nm
				b.disabled = true
				b.add_theme_stylebox_override("normal", _sb_btn_locked)
				b.add_theme_stylebox_override("disabled", _sb_btn_locked)


func _refresh_museum(econ: EconomyStateScript) -> void:
	var summary: Dictionary = econ.collection.get_museum_summary(econ)
	var pct: float = clampf(float(summary.get("completion_pct", 0.0)), 0.0, 100.0)
	var found_tot: int = int(summary.get("found_total", 0))
	var cat_tot: int = maxi(1, int(summary.get("catalog_total", 65)))
	var active_spec: Dictionary = econ.get_active_character_spec()
	var active_nm: String = str(active_spec.get("name", "The Slugger")).to_upper()
	var syn_d: Dictionary = summary.get("synergies", {}) as Dictionary
	var syn_f: int = int(syn_d.get("found", 0))
	var syn_t: int = maxi(1, int(syn_d.get("total", 6)))
	var gear_tot: int = maxi(1, EquipmentSystemScript.get_all_items().size())
	_pct_lbl.text = "ACTIVE: %s  ·  MUSEUM: %.1f%% (%d/%d)  ·  SYNERGIES: %d/%d  ·  GEAR: %d/%d" % [
		active_nm, pct, found_tot, cat_tot, syn_f, syn_t, econ.equipment_owned.size(), gear_tot
	]
	_museum_pct_lbl.text = "CLUBHOUSE MUSEUM COMPLETION: %.1f%%  (%d / %d DISCOVERED)" % [pct, found_tot, cat_tot]
	_museum_bar_fill.size.x = 980.0 * (pct * 0.01)

	for key: String in ["projectiles", "reactions", "boss_trophies", "rare_materials", "equipment", "cosmetic_trails"]:
		if not _museum_cards.has(key):
			continue
		var d: Dictionary = summary.get(key, {}) as Dictionary
		var ref: Dictionary = _museum_cards[key]
		var f: int = int(d.get("found", 0))
		var t: int = maxi(1, int(d.get("total", 1)))
		(ref["val"] as Label).text = "%d / %d" % [f, t]
		(ref["val"] as Label).add_theme_color_override("font_color", COL_GOLD if f >= t else COL_CYAN)

	var rec: Dictionary = summary.get("records", {}) as Dictionary
	_records_lbl.text = "LIFETIME VOXELS: %s  ·  LARGEST COLLAPSE: %d  ·  HIGHEST COMBO: x%d  ·  ASCENSIONS: %d  ·  MAX STAGE: %d" % [
		BigNumScript.fmt(float(rec.get("lifetime_voxels_destroyed", 0))),
		int(rec.get("largest_collapse_voxels", 0)),
		int(rec.get("highest_combo", 0)),
		int(rec.get("total_ascensions", 0)),
		int(rec.get("highest_stage_cleared", 0)),
	]


func _refresh_workshop_list() -> void:
	if _ws_list_box == null:
		return
	for ch: Node in _ws_list_box.get_children():
		ch.queue_free()
	var entries: Array[Dictionary] = _workshop_entries if not _workshop_entries.is_empty() else CustomStageLoaderScript.list_local_custom_stages()
	_ws_empty_lbl.visible = entries.is_empty()
	var shown: int = mini(entries.size(), 6)
	for i: int in range(shown):
		var item: Dictionary = entries[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_ws_list_box.add_child(row)
		var nm: String = str(item.get("name", item.get("title", "Custom Stage")))
		var pth: String = str(item.get("path", ""))
		var ok: bool = bool(item.get("ok", true))
		var lbl := Club.label("%s  (%s)" % [nm, "READY" if ok else str(item.get("error", "INVALID"))], 12, Club.PAPER if ok else COL_MUTED)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var pb := Club.button("PLAY .VOX", Vector2(102, 26), 11, ok)
		pb.focus_mode = Control.FOCUS_NONE
		pb.disabled = (not ok or pth.is_empty())
		pb.pressed.connect(func() -> void: play_custom_vox_path_requested.emit(pth))
		row.add_child(pb)


func _build_styles() -> void:
	_sb_tab_on = Club.box(Club.PANEL, Club.GOLD, 12, 6, 2)
	_sb_tab_off = Club.box(Club.NAVY, Club.LINE, 12, 6, 1)
	_sb_btn_equip = Club.box(Color(0.08, 0.24, 0.36, 0.98), COL_CYAN, 8, 4, 2)
	_sb_btn_active = Club.box(Color(0.32, 0.22, 0.04, 0.98), COL_GOLD, 8, 4, 2)
	_sb_btn_locked = Club.box(Color(0.10, 0.12, 0.18, 0.90), COL_LOCKED, 8, 4, 1)
	_sb_syn_locked = Club.box(Color(0.06, 0.08, 0.13, 0.94), COL_LOCKED, 12, 10, 1)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MuseumPanelRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(1060, 0)
	_panel.add_theme_stylebox_override("panel", Club.box(Club.NAVY, Club.GOLD, 16, 12, 2))
	center.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_panel.add_child(v)

	_build_header(v)
	_pages.clear()
	_pages.append(_build_equipment_page(v))
	_pages.append(_build_museum_page(v))
	_pages.append(_build_workshop_page(v))
	_pages.append(_build_roster_page(v))
	_pages.append(_build_synergies_page(v))
	_pages.append(_build_veterans_page(v))
	select_subtab(0)


func _build_header(parent: VBoxContainer) -> void:
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	parent.add_child(hdr)
	var icon := TextureRect.new()
	icon.texture = IconFactoryScript.get_icon("relic")
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(26, 26)
	hdr.add_child(icon)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 1)
	hdr.add_child(tv)
	tv.add_child(Club.label("ROSTER, EQUIPMENT, MUSEUM  &  .VOX WORKSHOP", 18, Club.GOLD))
	_pct_lbl = Club.label("MUSEUM COMPLETION: 0.0%", 12, COL_CYAN)
	tv.add_child(_pct_lbl)
	var cage_btn := Club.button("BATTING CAGE", Vector2(142, 34), 13, true)
	cage_btn.focus_mode = Control.FOCUS_NONE
	cage_btn.pressed.connect(func() -> void: batting_cage_requested.emit())
	hdr.add_child(cage_btn)
	var close_btn := Club.button("Close [F9]", Vector2(106, 34), 13)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(close_panel)
	hdr.add_child(close_btn)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 8)
	parent.add_child(tab_row)
	_subtab_btns.clear()
	var labels: PackedStringArray = ["EQUIPMENT (5 SLOTS)", "TROPHY MUSEUM", "WORKSHOP (.VOX)", "ROSTER (4)", "SYNERGIES (6)", "VETERANS"]
	for i: int in range(labels.size()):
		var tb := Club.button(labels[i], Vector2(0, 34), 12)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.focus_mode = Control.FOCUS_NONE
		tb.pressed.connect(select_subtab.bind(i))
		tab_row.add_child(tb)
		_subtab_btns.append(tb)


func _build_equipment_page(parent: VBoxContainer) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	parent.add_child(box)

	var preset_bar := PanelContainer.new()
	preset_bar.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.GOLD, 10, 6, 1))
	box.add_child(preset_bar)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 10)
	preset_bar.add_child(prow)
	prow.add_child(Club.label("BUILD PRESETS", 12, Club.GOLD))
	_preset_slots.clear()
	for idx: int in range(3):
		var slot_hb := HBoxContainer.new()
		slot_hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_hb.add_theme_constant_override("separation", 4)
		prow.add_child(slot_hb)
		var plbl := Club.label("P%d (Empty)" % (idx + 1), 11, COL_MUTED)
		plbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_hb.add_child(plbl)
		var sbtn := Club.button("Save", Vector2(54, 24), 11)
		sbtn.focus_mode = Control.FOCUS_NONE
		var s_idx: int = idx
		sbtn.pressed.connect(func() -> void: preset_save_requested.emit(s_idx))
		slot_hb.add_child(sbtn)
		var lbtn := Club.button("Load", Vector2(54, 24), 11)
		lbtn.focus_mode = Control.FOCUS_NONE
		lbtn.disabled = true
		lbtn.pressed.connect(func() -> void: preset_load_requested.emit(s_idx))
		slot_hb.add_child(lbtn)
		_preset_slots.append({"lbl": plbl, "save_btn": sbtn, "load_btn": lbtn})

	var eq_scroll := ScrollContainer.new()
	eq_scroll.custom_minimum_size = Vector2(0, 440)
	eq_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(eq_scroll)
	var slots_v := VBoxContainer.new()
	slots_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slots_v.add_theme_constant_override("separation", 5)
	eq_scroll.add_child(slots_v)

	_slot_rows.clear()
	for slot: String in EquipmentSystemScript.SLOTS:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 7, 1))
		slots_v.add_child(card)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		card.add_child(v)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 10)
		v.add_child(top)
		var sl := Club.label(str(SLOT_TITLES.get(slot, slot.to_upper())), 13, Club.GOLD)
		sl.custom_minimum_size = Vector2(96, 0)
		top.add_child(sl)
		var active_lbl := Club.label("EMPTY SLOT", 13, COL_MUTED)
		active_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(active_lbl)
		var uneq := Club.button("Unequip", Vector2(86, 26), 11)
		uneq.focus_mode = Control.FOCUS_NONE
		uneq.pressed.connect(func() -> void: unequip_slot_requested.emit(slot))
		top.add_child(uneq)
		var desc_lbl := Club.label("", 11, Club.MUTED)
		v.add_child(desc_lbl)
		var item_row := GridContainer.new()
		item_row.columns = 4
		item_row.add_theme_constant_override("h_separation", 6)
		item_row.add_theme_constant_override("v_separation", 4)
		v.add_child(item_row)
		var item_btns: Dictionary = {}
		for it: Dictionary in EquipmentSystemScript.get_slot_items(slot):
			var iid: String = str(it.get("id", ""))
			var ib := Button.new()
			ib.text = str(it.get("name", iid))
			ib.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ib.custom_minimum_size = Vector2(0, 28)
			ib.focus_mode = Control.FOCUS_NONE
			ib.add_theme_font_size_override("font_size", 11)
			ib.add_theme_color_override("font_color", Color.WHITE)
			ib.pressed.connect(func() -> void: equip_item_requested.emit(iid))
			item_row.add_child(ib)
			item_btns[iid] = ib
		_slot_rows[slot] = {"active_lbl": active_lbl, "desc_lbl": desc_lbl, "unequip_btn": uneq, "item_btns": item_btns}
	return box


func _build_museum_page(parent: VBoxContainer) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.visible = false
	parent.add_child(box)

	var prog_p := PanelContainer.new()
	prog_p.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.GOLD, 12, 8, 1))
	box.add_child(prog_p)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 5)
	prog_p.add_child(pv)
	_museum_pct_lbl = Club.label("CLUBHOUSE MUSEUM COMPLETION: 0.0%", 14, COL_GOLD)
	pv.add_child(_museum_pct_lbl)
	var bg := ColorRect.new()
	bg.custom_minimum_size = Vector2(980, 10)
	bg.color = Color(0.05, 0.08, 0.14, 0.94)
	pv.add_child(bg)
	_museum_bar_fill = ColorRect.new()
	_museum_bar_fill.size = Vector2(0, 10)
	_museum_bar_fill.color = COL_GOLD
	bg.add_child(_museum_bar_fill)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	box.add_child(grid)
	_museum_cards.clear()
	var defs: Array = [
		["projectiles", "PROJECTILE ENCYCLOPEDIA", "Base, Elemental, Void & 18 Evolutions"],
		["reactions", "ELEMENTAL REACTIONS", "Thermal Shock, Meltdown, Toxic & More"],
		["boss_trophies", "BOSS TROPHY SHELF", "5 Physical Sideline Boss Sculptures"],
		["rare_materials", "MATERIALS CATALOGED", "Destructible Masonry, Metal & Crystals"],
		["equipment", "BOSS & RARE GEAR", "5 Slots · 5 Boss Legendaries + 5 Rare"],
		["cosmetic_trails", "COSMETIC BALL TRAILS", "Unlockable Milestone Trail Themes"],
	]
	for d: Variant in defs:
		var cp := PanelContainer.new()
		cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cp.custom_minimum_size = Vector2(0, 102)
		cp.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 10, 1))
		grid.add_child(cp)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 4)
		cp.add_child(cv)
		cv.add_child(Club.label(str(d[1]), 12, Club.GOLD))
		var vl := Club.label("0 / 1", 24, COL_CYAN)
		cv.add_child(vl)
		var sl := Club.label(str(d[2]), 11, Club.MUTED)
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(sl)
		_museum_cards[str(d[0])] = {"val": vl, "sub": sl}

	var rec_p := PanelContainer.new()
	rec_p.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 8, 1))
	box.add_child(rec_p)
	_records_lbl = Club.label("LIFETIME VOXELS: 0", 12, Club.PAPER)
	_records_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rec_p.add_child(_records_lbl)
	return box


func _build_workshop_page(parent: VBoxContainer) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.visible = false
	parent.add_child(box)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 10)
	box.add_child(top_bar)
	var sample_btn := Club.button("PLAY SAMPLE .VOX STAGE", Vector2(214, 38), 13, true)
	sample_btn.focus_mode = Control.FOCUS_NONE
	sample_btn.pressed.connect(func() -> void: play_sample_vox_requested.emit())
	top_bar.add_child(sample_btn)
	var ed_btn := Club.button("OPEN 3D STAGE EDITOR", Vector2(204, 38), 13)
	ed_btn.focus_mode = Control.FOCUS_NONE
	ed_btn.pressed.connect(func() -> void: open_stage_editor_requested.emit())
	top_bar.add_child(ed_btn)
	_ws_status_lbl = Club.label("Drop .vox files in user://custom_stages/ or build one in the 3D Editor!", 12, Club.MUTED)
	_ws_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(_ws_status_lbl)

	var list_p := PanelContainer.new()
	list_p.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 8, 1))
	box.add_child(list_p)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 4)
	list_p.add_child(lv)
	lv.add_child(Club.label("LOCAL & STEAM WORKSHOP .VOX STAGES", 12, Club.GOLD))
	_ws_empty_lbl = Club.label("No local .vox files found yet — click PLAY SAMPLE .VOX STAGE above to test!", 12, Club.MUTED)
	lv.add_child(_ws_empty_lbl)
	_ws_list_box = VBoxContainer.new()
	_ws_list_box.add_theme_constant_override("separation", 4)
	lv.add_child(_ws_list_box)

	var leg_p := PanelContainer.new()
	leg_p.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 8, 1))
	box.add_child(leg_p)
	var leg_v := VBoxContainer.new()
	leg_v.add_theme_constant_override("separation", 4)
	leg_p.add_child(leg_v)
	leg_v.add_child(Club.label("MAGICA VOXEL MATERIAL-TAG PALETTE LEGEND", 12, Club.GOLD))
	var leg_grid := GridContainer.new()
	leg_grid.columns = 2
	leg_grid.add_theme_constant_override("h_separation", 18)
	leg_grid.add_theme_constant_override("v_separation", 3)
	leg_v.add_child(leg_grid)
	for entry: Dictionary in CustomStageLoaderScript.get_material_tag_legend():
		var txt := "[#%d %s] %s — %s" % [
			int(entry.get("palette_index", 0)),
			str(entry.get("color_hex", "")),
			str(entry.get("tag", "")),
			str(entry.get("role", "")),
		]
		var ll := Club.label(txt, 11, Club.PAPER)
		ll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		leg_grid.add_child(ll)
	return box


func _build_roster_page(parent: VBoxContainer) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.visible = false
	parent.add_child(box)

	var top_p := PanelContainer.new()
	top_p.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.GOLD, 12, 7, 1))
	box.add_child(top_p)
	_roster_relics_lbl = Club.label("RELICS AVAILABLE: 0  ·  UNLOCK CHARACTERS WITH RELICS + MILESTONES", 12, COL_GOLD)
	_roster_relics_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_p.add_child(_roster_relics_lbl)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	box.add_child(grid)
	_char_cards.clear()

	for spec: Dictionary in CharacterSystemScript.get_all_characters():
		var cid: String = str(spec.get("id", ""))
		var accent: Color = spec.get("accent_color", COL_GOLD) as Color
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, 178)
		card.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 10, 1))
		grid.add_child(card)

		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 4)
		card.add_child(cv)

		var hdr := HBoxContainer.new()
		hdr.add_theme_constant_override("separation", 8)
		cv.add_child(hdr)
		var nm_lbl := Club.label("%s  ·  %s" % [str(spec.get("name", cid)).to_upper(), str(spec.get("weapon_name", ""))], 14, accent)
		nm_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hdr.add_child(nm_lbl)
		var status_lbl := Club.label("LOCKED", 11, COL_MUTED)
		hdr.add_child(status_lbl)

		var desc_lbl := Club.label(str(spec.get("desc", "")), 11, Club.PAPER)
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cv.add_child(desc_lbl)

		var req_lbl := Club.label(CharacterSystemScript.get_unlock_requirement_text(cid), 11, COL_MUTED)
		cv.add_child(req_lbl)

		var btn := Button.new()
		btn.text = "LOCKED"
		btn.custom_minimum_size = Vector2(0, 32)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 12)
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.pressed.connect(func() -> void: _on_character_btn_pressed(cid))
		cv.add_child(btn)

		_char_cards[cid] = {"status_lbl": status_lbl, "req_lbl": req_lbl, "action_btn": btn, "card": card}
	return box


func _on_character_btn_pressed(cid: String) -> void:
	if _last_econ == null:
		return
	if _last_econ.is_character_unlocked(cid):
		character_select_requested.emit(cid)
	elif _last_econ.can_unlock_character(cid):
		character_unlock_requested.emit(cid)


func _refresh_roster(econ: EconomyStateScript) -> void:
	if _roster_relics_lbl == null or econ == null:
		return
	var relics_bal: int = int(round(econ.ledger.get_balance("relics"))) if econ.ledger != null else 0
	_roster_relics_lbl.text = "RELICS: %d  ·  HIGHEST STAGE: %d  ·  ASCENSIONS: %d  ·  UNLOCKED: %d/4" % [
		relics_bal, econ.highest_stage_cleared, econ.total_ascensions, econ.characters_unlocked.size()
	]
	for spec: Dictionary in CharacterSystemScript.get_all_characters():
		var cid: String = str(spec.get("id", ""))
		if not _char_cards.has(cid):
			continue
		var ref: Dictionary = _char_cards[cid]
		var st_lbl: Label = ref["status_lbl"]
		var req_lbl: Label = ref["req_lbl"]
		var btn: Button = ref["action_btn"]
		var unlocked: bool = econ.is_character_unlocked(cid)
		var active: bool = (econ.active_character_id == cid)
		var can_buy: bool = (not unlocked) and econ.can_unlock_character(cid)
		var cost_r: int = int(spec.get("cost_relics", 0))
		if active:
			st_lbl.text = "★ ACTIVE"
			st_lbl.add_theme_color_override("font_color", COL_GOLD)
			req_lbl.text = "Active Weapon Archetype · %s" % str(spec.get("title", ""))
			req_lbl.add_theme_color_override("font_color", COL_GOLD)
			btn.text = "★ EQUIPPED"
			btn.disabled = true
			btn.add_theme_stylebox_override("normal", _sb_btn_active)
			btn.add_theme_stylebox_override("disabled", _sb_btn_active)
		elif unlocked:
			st_lbl.text = "UNLOCKED"
			st_lbl.add_theme_color_override("font_color", COL_GREEN)
			req_lbl.text = "Unlocked · Ready to Equip"
			req_lbl.add_theme_color_override("font_color", COL_CYAN)
			btn.text = "EQUIP %s" % str(spec.get("name", cid)).to_upper()
			btn.disabled = false
			btn.add_theme_stylebox_override("normal", _sb_btn_equip)
		elif can_buy:
			st_lbl.text = "READY"
			st_lbl.add_theme_color_override("font_color", COL_CYAN)
			req_lbl.text = "Requirement Met: %s" % CharacterSystemScript.get_unlock_requirement_text(cid)
			req_lbl.add_theme_color_override("font_color", COL_GREEN)
			btn.text = "UNLOCK (%d RELICS)" % cost_r
			btn.disabled = false
			btn.add_theme_stylebox_override("normal", _sb_btn_equip)
		else:
			st_lbl.text = "LOCKED"
			st_lbl.add_theme_color_override("font_color", COL_LOCKED)
			req_lbl.text = "Requires: %s" % CharacterSystemScript.get_unlock_requirement_text(cid)
			req_lbl.add_theme_color_override("font_color", COL_MUTED)
			btn.text = "LOCKED (%d RELICS)" % cost_r
			btn.disabled = true
			btn.add_theme_stylebox_override("normal", _sb_btn_locked)
			btn.add_theme_stylebox_override("disabled", _sb_btn_locked)


func _build_synergies_page(parent: VBoxContainer) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.visible = false
	parent.add_child(box)

	var top_p := PanelContainer.new()
	top_p.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.GOLD, 12, 8, 1))
	box.add_child(top_p)
	_synergy_hdr_lbl = Club.label("SYNERGIES DISCOVERED: 0 / 6  ·  CHEMISTRY MASTERY: +0% SCRAP", 13, COL_GOLD)
	_synergy_hdr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_p.add_child(_synergy_hdr_lbl)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	box.add_child(grid)
	_synergy_cards.clear()

	for spec: Dictionary in ProjectileSynergyScript.get_catalog():
		var sid: String = str(spec.get("id", ""))
		var accent: Color = spec.get("color", COL_GOLD) if spec.get("color", COL_GOLD) is Color else Color.html(str(spec.get("color", "#FFD13D")))
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, 154)
		card.add_theme_stylebox_override("panel", _sb_syn_locked)
		grid.add_child(card)

		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 4)
		card.add_child(cv)

		var title_lbl := Club.label("???", 14, COL_LOCKED)
		cv.add_child(title_lbl)
		var recipe_lbl := Club.label("UNDISCOVERED", 11, COL_MUTED)
		cv.add_child(recipe_lbl)
		var desc_lbl := Club.label("HINT: %s" % str(spec.get("clue", "")), 11, COL_MUTED)
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cv.add_child(desc_lbl)
		var count_lbl := Club.label("TRIGGERED: 0×", 11, COL_LOCKED)
		cv.add_child(count_lbl)

		_synergy_cards[sid] = {
			"card": card,
			"title": title_lbl,
			"recipe": recipe_lbl,
			"desc": desc_lbl,
			"count": count_lbl,
			"accent": accent,
			"spec": spec,
			"sb_found": Club.box(Club.PANEL, accent, 12, 10, 2),
		}
	return box


func _refresh_synergies(econ: EconomyStateScript) -> void:
	if _synergy_hdr_lbl == null or econ == null or econ.collection == null:
		return
	var summary: Dictionary = econ.collection.get_museum_summary(econ)
	var syn: Dictionary = summary.get("synergies", {}) as Dictionary
	var found: int = int(syn.get("found", 0))
	var total: int = maxi(1, int(syn.get("total", 6)))
	var found_list: Array = syn.get("list", []) if syn.get("list", []) is Array else []
	var counts: Dictionary = syn.get("counts", {}) if syn.get("counts", {}) is Dictionary else {}
	var mult: float = float(syn.get("scrap_mult", 1.0))
	var bonus_pct: int = int(round((mult - 1.0) * 100.0))
	_synergy_hdr_lbl.text = "SYNERGIES DISCOVERED: %d / %d  ·  CHEMISTRY MASTERY: +%d%% SCRAP" % [found, total, bonus_pct]

	for sid: String in _synergy_cards.keys():
		var ref: Dictionary = _synergy_cards[sid]
		var card: PanelContainer = ref["card"]
		var title_lbl: Label = ref["title"]
		var recipe_lbl: Label = ref["recipe"]
		var desc_lbl: Label = ref["desc"]
		var count_lbl: Label = ref["count"]
		var accent: Color = ref["accent"]
		var spec: Dictionary = ref["spec"]
		var discovered: bool = found_list.has(sid)
		var cnt: int = int(counts.get(sid, 0))
		if discovered:
			card.add_theme_stylebox_override("panel", ref["sb_found"])
			title_lbl.text = str(spec.get("name", sid)).to_upper()
			title_lbl.add_theme_color_override("font_color", accent)
			recipe_lbl.text = str(spec.get("recipe", "")).to_upper()
			recipe_lbl.add_theme_color_override("font_color", COL_GOLD)
			desc_lbl.text = str(spec.get("desc", ""))
			desc_lbl.add_theme_color_override("font_color", Club.PAPER)
			count_lbl.text = "TRIGGERED: %d×" % cnt
			count_lbl.add_theme_color_override("font_color", COL_GREEN)
		else:
			card.add_theme_stylebox_override("panel", _sb_syn_locked)
			title_lbl.text = "???"
			title_lbl.add_theme_color_override("font_color", COL_LOCKED)
			recipe_lbl.text = "UNDISCOVERED"
			recipe_lbl.add_theme_color_override("font_color", COL_MUTED)
			desc_lbl.text = "HINT: %s" % str(spec.get("clue", ""))
			desc_lbl.add_theme_color_override("font_color", COL_MUTED)
			count_lbl.text = "TRIGGERED: 0×"
			count_lbl.add_theme_color_override("font_color", COL_LOCKED)


func _build_veterans_page(parent: VBoxContainer) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.visible = false
	parent.add_child(box)

	var top_p := PanelContainer.new()
	top_p.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.GOLD, 12, 8, 1))
	box.add_child(top_p)
	_vet_hdr_lbl = Club.label("NAMED CREW VETERANS  ·  FAVORITES KEPT ON ASCENSION: 0 / 3", 13, COL_GOLD)
	_vet_hdr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_p.add_child(_vet_hdr_lbl)

	_vet_empty_lbl = Club.label("Hire your first Demolition Crew member in the Workshop [TAB] to recruit Hank!", 12, COL_MUTED)
	_vet_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_vet_empty_lbl)

	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 400)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(sc)
	_vet_grid = GridContainer.new()
	_vet_grid.columns = 2
	_vet_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vet_grid.add_theme_constant_override("h_separation", 10)
	_vet_grid.add_theme_constant_override("v_separation", 8)
	sc.add_child(_vet_grid)
	return box


func _refresh_veterans(econ: EconomyStateScript) -> void:
	if _vet_grid == null or econ == null or econ.meta == null or econ.meta.crew_roster == null:
		return
	for ch: Node in _vet_grid.get_children():
		ch.queue_free()
	var roster: Array[Dictionary] = econ.meta.crew_roster.get_roster()
	var favs: int = econ.meta.crew_roster.get_favorites().size()
	_vet_hdr_lbl.text = "NAMED CREW VETERANS (%d)  ·  FAVORITES KEPT ON ASCENSION: %d / 3" % [roster.size(), favs]
	_vet_empty_lbl.visible = roster.is_empty()
	for emp: Dictionary in roster:
		var eid: String = str(emp.get("id", ""))
		var fav: bool = bool(emp.get("favorited", false))
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", Club.box(Club.PANEL, COL_GOLD if fav else Club.LINE, 10, 8, 2 if fav else 1))
		_vet_grid.add_child(card)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 3)
		card.add_child(v)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 8)
		v.add_child(top)
		var sw := ColorRect.new()
		sw.custom_minimum_size = Vector2(18, 18)
		sw.color = Color.html(str(emp.get("color_hex", "#38E8FF")))
		top.add_child(sw)
		var nl := Club.label("%s  ·  Lv%d %s" % [str(emp.get("name", "Hank")).to_upper(), int(emp.get("level", 1)), str(emp.get("rank_title", "Rookie"))], 13, COL_GOLD if fav else Club.PAPER)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(nl)
		var fbtn := Club.button("★ KEPT (%d/3)" % favs if fav else "☆ KEEP (%d/3)" % favs, Vector2(114, 24), 10, fav)
		fbtn.focus_mode = Control.FOCUS_NONE
		fbtn.pressed.connect(func() -> void: crew_favorite_toggled.emit(eid))
		top.add_child(fbtn)
		v.add_child(Club.label("%s — %s" % [str(emp.get("trait_name", "")), str(emp.get("trait_desc", ""))], 11, COL_CYAN))
		v.add_child(Club.label("VOXELS: %s  ·  COLLAPSES: %d  ·  ASCENSIONS: %d" % [
			BigNumScript.fmt(float(emp.get("voxels_destroyed", 0))),
			int(emp.get("collapses_caused", 0)),
			int(emp.get("ascensions_served", 0)),
		], 10, COL_MUTED))
