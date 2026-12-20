class_name SettingsMenu
extends CanvasLayer

const Club := preload("res://scripts/ui/clubhouse.gd")

## Steam Deck (1280x800) & Desktop pause/settings overlay bound to SettingsManager.
## Styled to match Voxel Slugger's beveled dark-slate workshop theme with custom
## IconFactory section icons and clean grouped cards.

const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")

signal resume_requested
signal restart_requested
signal quit_requested
signal hide_contract_offers_toggled(hidden: bool)

const COL_BG_MODAL := Color(0.044, 0.058, 0.114, 0.96)
const COL_SUB_BG := Color(0.028, 0.040, 0.082, 0.90)
const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_RED := Color(1.0, 0.30, 0.34, 1.0)
const COL_BORDER := Color(0.24, 0.42, 0.66, 0.76)
const COL_TEXT := Color(0.96, 0.97, 1.0, 1.0)
const COL_MUTED := Color(0.66, 0.76, 0.88, 1.0)

const SHOT_ATLAS = preload("res://scripts/ui/projectile_atlas.res")
const NumberFormat := preload("res://scripts/incremental/big_num.gd")
const FPS_CAPS: Array[int] = [0, 60, 120, 144]

var _backdrop: ColorRect
var _resume_btn: Button
var _window_opt: OptionButton
var _vsync_chk: CheckButton
var _fps_opt: OptionButton
var _bloom_chk: CheckButton
var _ssao_chk: CheckButton
var _shadow_opt: OptionButton
var _tempo_opt: OptionButton
var _hide_contracts_chk: CheckButton
var _master_slider: HSlider
var _master_pct: Label
var _sfx_slider: HSlider
var _sfx_pct: Label
var _rumble_chk: CheckButton

var _heading: Label
var _restart: Button
var _motion: CheckButton
var _pages: Array[Control] = []
var _tabs: Array[Button] = []
var _stats: Array[Label] = []
var _active_page := 0
var _is_open: bool = false
var _syncing_ui: bool = false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	close_menu()


func is_open() -> bool:
	return _is_open


func open_menu(sim: GameSim = null) -> void:
	var title := sim == null or sim.phase == VoxelTypes.GamePhase.TITLE
	_resume_btn.text = "BACK" if title else "RESUME"
	_heading.text = "CLUBHOUSE" if title else "PAUSED"
	_restart.visible = not title
	if sim != null:
		var e = sim.economy
		var values := [str(sim.score), str(sim.high_score), "x%d" % sim.max_combo, str(e.highest_stage_cleared), NumberFormat.fmt(e.run_scrap), NumberFormat.fmt(e.lifetime_scrap), str(e.total_ascensions), str(e.total_permits_earned)]
		for i: int in range(values.size()):
			_stats[i].text = values[i]
	select_page(0)
	_is_open = true
	visible = true
	if _backdrop != null:
		_backdrop.visible = true
	_sync_from_manager()
	if _resume_btn != null:
		_resume_btn.call_deferred("grab_focus")


func close_menu() -> void:
	_is_open = false
	visible = false
	if _backdrop != null:
		_backdrop.visible = false


func set_hide_contract_offers(hidden: bool) -> void:
	if _hide_contracts_chk == null:
		return
	_syncing_ui = true
	_hide_contracts_chk.button_pressed = hidden
	_syncing_ui = false


func _get_manager() -> Node:
	return get_node_or_null("/root/SettingsManager")


func _sync_from_manager() -> void:
	var mgr := _get_manager()
	if mgr == null or not mgr.has_method("get_settings"):
		return
	var cfg: Dictionary = mgr.call("get_settings")
	_syncing_ui = true

	_window_opt.selected = clampi(int(cfg.get("window_mode", 0)), 0, 2)
	_vsync_chk.button_pressed = bool(cfg.get("vsync", true))

	var cap := int(cfg.get("fps_cap", 0))
	var cap_idx := FPS_CAPS.find(cap)
	_fps_opt.selected = cap_idx if cap_idx >= 0 else 0

	_bloom_chk.button_pressed = bool(cfg.get("bloom_enabled", true))
	_ssao_chk.button_pressed = bool(cfg.get("ssao_enabled", true))
	_shadow_opt.selected = clampi(int(cfg.get("shadow_quality", 2)), 0, 2)
	if _tempo_opt != null:
		_tempo_opt.selected = clampi(int(cfg.get("gameplay_tempo", 1)), 0, 2)

	var m_vol := clampf(float(cfg.get("master_vol", 0.85)), 0.0, 1.0)
	_master_slider.value = m_vol
	_master_pct.text = "%d%%" % int(round(m_vol * 100.0))

	var s_vol := clampf(float(cfg.get("sfx_vol", 0.85)), 0.0, 1.0)
	_sfx_slider.value = s_vol
	_sfx_pct.text = "%d%%" % int(round(s_vol * 100.0))

	_rumble_chk.button_pressed = bool(cfg.get("rumble_enabled", true))

	_motion.button_pressed = bool(cfg.get("reduce_menu_motion", false))
	_syncing_ui = false


func _apply_setting(key: String, value: Variant) -> void:
	if _syncing_ui:
		return
	var mgr := _get_manager()
	if mgr != null and mgr.has_method("set_setting"):
		mgr.call("set_setting", key, value, true)


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.015, 0.025, 0.06, 0.78)
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(1040, 0)
	card.add_theme_stylebox_override("panel", Club.box(Club.NAVY, Club.LINE, 24, 20, 2))
	center.add_child(card)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	card.add_child(root_v)

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	root_v.add_child(line)
	line.add_child(_make_icon("ball_standard", 36))
	_heading = Club.label("CLUBHOUSE", 27, Club.GOLD)
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_heading)
	_resume_btn = Club.button("RESUME", Vector2(162, 46), 17, true)
	_resume_btn.pressed.connect(func() -> void: resume_requested.emit())
	line.add_child(_resume_btn)
	Club.seam(root_v)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	root_v.add_child(tabs)
	for title: String in ["Settings", "Controls", "Projectiles", "Player stats"]:
		var btn := Club.button(title, Vector2(0, 42), 16)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(select_page.bind(_tabs.size()))
		tabs.add_child(btn)
		_tabs.append(btn)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.custom_minimum_size.y = 376
	root_v.add_child(body)
	_pages.append(body)
	var left := VBoxContainer.new()
	var right := VBoxContainer.new()
	for column: VBoxContainer in [left, right]:
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 10)
		body.add_child(column)
	# --- SECTION 1: DISPLAY & GRAPHICS ---
	var gfx_v := _make_section(left, "upg_expand", "DISPLAY & GRAPHICS")
	var gfx_grid := GridContainer.new()
	gfx_grid.columns = 2
	gfx_grid.add_theme_constant_override("h_separation", 20)
	gfx_grid.add_theme_constant_override("v_separation", 6)
	gfx_v.add_child(gfx_grid)

	gfx_grid.add_child(_make_row_label("Window Mode"))
	_window_opt = OptionButton.new()
	_window_opt.add_item("Windowed", 0)
	_window_opt.add_item("Borderless", 1)
	_window_opt.add_item("Fullscreen", 2)
	_window_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_window_opt.item_selected.connect(func(idx: int) -> void: _apply_setting("window_mode", idx))
	gfx_grid.add_child(_window_opt)

	gfx_grid.add_child(_make_row_label("V-Sync"))
	_vsync_chk = CheckButton.new()
	_vsync_chk.text = "Enabled"
	_vsync_chk.toggled.connect(func(on: bool) -> void: _apply_setting("vsync", on))
	gfx_grid.add_child(_vsync_chk)

	gfx_grid.add_child(_make_row_label("FPS Cap"))
	_fps_opt = OptionButton.new()
	_fps_opt.add_item("Uncapped", 0)
	_fps_opt.add_item("60 FPS", 1)
	_fps_opt.add_item("120 FPS", 2)
	_fps_opt.add_item("144 FPS", 3)
	_fps_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fps_opt.item_selected.connect(func(idx: int) -> void:
		var cap := FPS_CAPS[clampi(idx, 0, FPS_CAPS.size() - 1)]
		_apply_setting("fps_cap", cap)
	)
	gfx_grid.add_child(_fps_opt)

	gfx_grid.add_child(_make_row_label("Bloom / Glow"))
	_bloom_chk = CheckButton.new()
	_bloom_chk.text = "Enabled"
	_bloom_chk.toggled.connect(func(on: bool) -> void: _apply_setting("bloom_enabled", on))
	gfx_grid.add_child(_bloom_chk)

	gfx_grid.add_child(_make_row_label("SSAO"))
	_ssao_chk = CheckButton.new()
	_ssao_chk.text = "Enabled"
	_ssao_chk.toggled.connect(func(on: bool) -> void: _apply_setting("ssao_enabled", on))
	gfx_grid.add_child(_ssao_chk)

	gfx_grid.add_child(_make_row_label("Shadow Quality"))
	_shadow_opt = OptionButton.new()
	_shadow_opt.add_item("Low", 0)
	_shadow_opt.add_item("Medium", 1)
	_shadow_opt.add_item("High", 2)
	_shadow_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shadow_opt.item_selected.connect(func(idx: int) -> void: _apply_setting("shadow_quality", idx))
	gfx_grid.add_child(_shadow_opt)

	# --- SECTION 2: GAMEPLAY & TEMPO ---
	var gp_v := _make_section(right, "tempo", "GAMEPLAY & TEMPO")
	var gp_grid := GridContainer.new()
	gp_grid.columns = 2
	gp_grid.add_theme_constant_override("h_separation", 20)
	gp_grid.add_theme_constant_override("v_separation", 6)
	gp_v.add_child(gp_grid)

	gp_grid.add_child(_make_row_label("Gameplay Tempo [F1-F3]"))
	_tempo_opt = OptionButton.new()
	_tempo_opt.add_item("A: Fast Arcade", 0)
	_tempo_opt.add_item("B: Balanced", 1)
	_tempo_opt.add_item("C: Deliberate", 2)
	_tempo_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tempo_opt.item_selected.connect(func(idx: int) -> void: _apply_setting("gameplay_tempo", idx))
	gp_grid.add_child(_tempo_opt)

	gp_grid.add_child(_make_row_label("Hide Contract Offers"))
	_hide_contracts_chk = CheckButton.new()
	_hide_contracts_chk.text = "Hidden"
	_hide_contracts_chk.toggled.connect(func(on: bool) -> void:
		if not _syncing_ui:
			hide_contract_offers_toggled.emit(on)
	)
	gp_grid.add_child(_hide_contracts_chk)

	# --- SECTION 3: AUDIO & CONTROLS ---
	var aud_v := _make_section(right, "dash", "AUDIO & CONTROLS")
	var aud_grid := GridContainer.new()
	aud_grid.columns = 2
	aud_grid.add_theme_constant_override("h_separation", 20)
	aud_grid.add_theme_constant_override("v_separation", 6)
	aud_v.add_child(aud_grid)

	aud_grid.add_child(_make_row_label("Master Volume"))
	var master_row := HBoxContainer.new()
	master_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	master_row.add_theme_constant_override("separation", 10)
	aud_grid.add_child(master_row)

	_master_slider = HSlider.new()
	_master_slider.min_value = 0.0
	_master_slider.max_value = 1.0
	_master_slider.step = 0.05
	_master_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_master_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_master_slider.value_changed.connect(func(val: float) -> void:
		_master_pct.text = "%d%%" % int(round(val * 100.0))
		_apply_setting("master_vol", val)
	)
	master_row.add_child(_master_slider)

	_master_pct = _make_label("85%", 14, COL_TEXT)
	_master_pct.custom_minimum_size = Vector2(46, 0)
	_master_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	master_row.add_child(_master_pct)

	aud_grid.add_child(_make_row_label("SFX Volume"))
	var sfx_row := HBoxContainer.new()
	sfx_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sfx_row.add_theme_constant_override("separation", 10)
	aud_grid.add_child(sfx_row)

	_sfx_slider = HSlider.new()
	_sfx_slider.min_value = 0.0
	_sfx_slider.max_value = 1.0
	_sfx_slider.step = 0.05
	_sfx_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sfx_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sfx_slider.value_changed.connect(func(val: float) -> void:
		_sfx_pct.text = "%d%%" % int(round(val * 100.0))
		_apply_setting("sfx_vol", val)
	)
	sfx_row.add_child(_sfx_slider)

	_sfx_pct = _make_label("85%", 14, COL_TEXT)
	_sfx_pct.custom_minimum_size = Vector2(46, 0)
	_sfx_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sfx_row.add_child(_sfx_pct)

	aud_grid.add_child(_make_row_label("Controller Rumble"))
	_rumble_chk = CheckButton.new()
	_rumble_chk.text = "Enabled"
	_rumble_chk.toggled.connect(func(on: bool) -> void: _apply_setting("rumble_enabled", on))
	aud_grid.add_child(_rumble_chk)

	aud_grid.add_child(_make_row_label("Reduce menu motion"))
	_motion = CheckButton.new()
	_motion.text = "Enabled"
	_motion.toggled.connect(func(on: bool) -> void: _apply_setting("reduce_menu_motion", on))
	aud_grid.add_child(_motion)
	for node: Node in body.find_children("*", "Control", true, false):
		if node is BaseButton or node is HSlider:
			node.add_theme_stylebox_override("focus", Club.focus_ring())
			node.custom_minimum_size.y = 44
		if node is CheckButton:
			var toggle := node as CheckButton
			toggle.text = "On" if toggle.button_pressed else "Off"
			toggle.toggled.connect(func(enabled: bool) -> void: toggle.text = "On" if enabled else "Off")
			toggle.add_theme_color_override("font_pressed_color", Club.GOLD)
			toggle.add_theme_stylebox_override("hover", Club.box(Club.PANEL, Club.LINE))
		if node is HSlider:
			node.add_theme_stylebox_override("grabber_area", Club.box(Club.GOLD, Club.GOLD, 0, 3))
			node.add_theme_stylebox_override("grabber_area_highlight", Club.box(Club.PAPER, Club.PAPER, 0, 3))
		if node is OptionButton:
			node.add_theme_stylebox_override("normal", Club.box(Club.PANEL, Club.LINE))
			node.add_theme_stylebox_override("hover", Club.box(Club.PANEL, Club.GOLD))
	_build_guide(root_v)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	root_v.add_child(footer)
	var hint := Club.label("Esc / B   Back      •      Arrows / D-pad   Navigate", 14, Club.MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(hint)
	_restart = Club.button("Restart stage", Vector2(166, 42), 15)
	_restart.pressed.connect(func() -> void: restart_requested.emit())
	footer.add_child(_restart)
	var quit_btn := Club.button("Quit to desktop", Vector2(166, 42), 15)
	quit_btn.add_theme_color_override("font_color", Color("ffa7a1"))
	quit_btn.pressed.connect(func() -> void: quit_requested.emit())
	footer.add_child(quit_btn)
	select_page(0)


func select_page(index: int) -> void:
	_active_page = index
	for i: int in range(_pages.size()):
		_pages[i].visible = i == index
		_tabs[i].add_theme_stylebox_override("normal", Club.box(Club.PANEL if i == index else Club.NAVY, Club.GOLD if i == index else Club.LINE, 12, 7, 2))
		_tabs[i].add_theme_color_override("font_color", Club.GOLD if i == index else Club.MUTED)
	if _is_open:
		_tabs[index].call_deferred("grab_focus")


func _page(parent: Control, columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.custom_minimum_size.y = 376
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	parent.add_child(grid)
	_pages.append(grid)
	return grid


func _tile(grid: GridContainer, icon: String) -> HBoxContainer:
	var tile := PanelContainer.new()
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tile.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 16, 6))
	grid.add_child(tile)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	tile.add_child(row)
	if not icon.is_empty():
		row.add_child(_make_icon(icon, 44))
	return row


func _build_guide(parent: Control) -> void:
	var controls := _page(parent, 1)
	for fields: Array in [
		["ACTION", "KEYBOARD / MOUSE", "CONTROLLER"],
		["Move and aim", "WASD and mouse", "Left and right sticks"],
		["Serve or swing", "Left click", "X or RT"],
		["Charge swing", "Hold left click, release to hit", "Hold X or RT, then release"],
		["Bunt", "Hold right click", "Hold LT"],
		["Jump / dash", "Space / Shift", "A / B or RB"],
		["Workshop", "Tab or E", "Y"],
		["Pause / restart", "Esc / R", "Start / Back"],
		["Menu select / close", "Enter / Esc", "A / B"],
		["Gameplay tempo", "F1 / F2 / F3", "Settings > Gameplay tempo"],
		["Echo clone / element", "Q or F / 1-4", "LB"],
		["Contract pick / skip / cycle", "C / V / X", "D-pad up / down / left or right"]
	]:
		var row := _tile(controls, "")
		for field: String in fields:
			var label := Club.label(field, 15, Club.GOLD if fields[0] == "ACTION" else Club.PAPER)
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(label)
	var shots := _page(parent, 2)
	var index := 0
	for data: Array in [
		["League", "Red stitches mark the standard ball."],
		["Ember", "Fire ignites flammable material."],
		["Glacier", "Frost freezes targets for a follow-up hit."],
		["Volt", "Lightning chains through conductors."],
		["Echo", "A smaller copy created by a split."],
		["Meteor", "Gold armor marks a meteor strike."],
		["Mine", "Incoming turret shot. Swing to parry."],
		["Counter", "Cyan fins mark a reflected turret shot."]
	]:
		var row := _tile(shots, "")
		var tile := AtlasTexture.new()
		tile.atlas = SHOT_ATLAS
		tile.region = Rect2(index % 4 * 128, index / 4 * 128, 128, 128)
		var portrait := TextureRect.new()
		portrait.texture = tile
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.custom_minimum_size = Vector2(72, 72)
		portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(portrait)
		index += 1
		var copy := VBoxContainer.new()
		copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(copy)
		copy.add_child(Club.label(data[0], 18, Club.GOLD))
		copy.add_child(Club.label(data[1], 15, Club.PAPER))
	var stats := _page(parent, 2)
	for text: String in ["Score", "High score", "Best combo this run", "Highest stage cleared", "Run scrap", "Lifetime scrap", "Ascensions", "Permits earned"]:
		var row := _tile(stats, "")
		var key := Club.label(text, 17, Club.MUTED)
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(key)
		var value := Club.label("0", 24, Club.GOLD)
		row.add_child(value)
		_stats.append(value)


func _make_section(parent: VBoxContainer, icon_id: String, title: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_panel_style(COL_SUB_BG, Color(0.20, 0.34, 0.54, 0.55), 10, 1, 14, 10, 0))
	parent.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 7)
	v.add_child(hdr)
	hdr.add_child(_make_icon(icon_id, 17))
	hdr.add_child(_make_label(title, 13, COL_GOLD))
	return v


func _make_icon(icon_id: String, sz: int) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = IconFactoryScript.get_icon(icon_id)
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(sz, sz)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


func _make_row_label(text: String) -> Label:
	var lbl := _make_label(text, 14, COL_MUTED)
	lbl.custom_minimum_size = Vector2(190, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return lbl


func _make_panel_style(
	bg: Color,
	border: Color,
	radius: int,
	border_w: int,
	pad_x: int,
	pad_y: int,
	shadow_sz: int = 0
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if shadow_sz > 0:
		sb.shadow_size = shadow_sz
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.46)
		sb.shadow_offset = Vector2(0, 4)
	return sb


