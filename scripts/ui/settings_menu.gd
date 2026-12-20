class_name SettingsMenu
extends CanvasLayer

## Steam Deck (1280x800) & Desktop pause/settings overlay bound to SettingsManager.
## Styled to match Voxel Slugger's beveled dark-slate workshop theme with custom
## IconFactory section icons and clean grouped cards.

const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")

signal resume_requested
signal restart_requested
signal quit_requested

const COL_BG_MODAL := Color(0.044, 0.058, 0.114, 0.96)
const COL_SUB_BG := Color(0.028, 0.040, 0.082, 0.90)
const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_RED := Color(1.0, 0.30, 0.34, 1.0)
const COL_BORDER := Color(0.24, 0.42, 0.66, 0.76)
const COL_TEXT := Color(0.96, 0.97, 1.0, 1.0)
const COL_MUTED := Color(0.66, 0.76, 0.88, 1.0)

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
var _master_slider: HSlider
var _master_pct: Label
var _sfx_slider: HSlider
var _sfx_pct: Label
var _rumble_chk: CheckButton

var _is_open: bool = false
var _syncing_ui: bool = false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	close_menu()


func is_open() -> bool:
	return _is_open


func open_menu() -> void:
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
	card.custom_minimum_size = Vector2(660, 0)
	card.add_theme_stylebox_override("panel", _make_panel_style(COL_BG_MODAL, COL_GOLD, 16, 2, 28, 20, 14))
	center.add_child(card)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	card.add_child(root_v)

	# Warm amber header bar
	var hdr_bar := PanelContainer.new()
	hdr_bar.add_theme_stylebox_override("panel", _make_panel_style(Color(0.14, 0.10, 0.04, 0.94), COL_GOLD, 10, 1, 14, 8, 0))
	root_v.add_child(hdr_bar)

	var hdr_row := HBoxContainer.new()
	hdr_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr_row.add_theme_constant_override("separation", 10)
	hdr_bar.add_child(hdr_row)
	hdr_row.add_child(_make_icon("tempo", 24))
	hdr_row.add_child(_make_label("PAUSED & SETTINGS", 24, COL_GOLD))

	# Primary Resume / Restart row
	var top_actions := HBoxContainer.new()
	top_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	top_actions.add_theme_constant_override("separation", 14)
	root_v.add_child(top_actions)

	_resume_btn = _make_button("RESUME", COL_CYAN, Vector2(220, 44), 17)
	_resume_btn.icon = IconFactoryScript.get_icon("bat")
	_resume_btn.expand_icon = true
	_resume_btn.pressed.connect(func() -> void: resume_requested.emit())
	top_actions.add_child(_resume_btn)

	var restart_btn := _make_button("RESTART STAGE", COL_GOLD, Vector2(220, 44), 17)
	restart_btn.icon = IconFactoryScript.get_icon("upg_recycle")
	restart_btn.expand_icon = true
	restart_btn.pressed.connect(func() -> void: restart_requested.emit())
	top_actions.add_child(restart_btn)

	# --- SECTION 1: DISPLAY & GRAPHICS ---
	var gfx_v := _make_section(root_v, "upg_expand", "DISPLAY & GRAPHICS")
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
	var gp_v := _make_section(root_v, "tempo", "GAMEPLAY & TEMPO")
	var gp_grid := GridContainer.new()
	gp_grid.columns = 2
	gp_grid.add_theme_constant_override("h_separation", 20)
	gp_grid.add_theme_constant_override("v_separation", 6)
	gp_v.add_child(gp_grid)

	gp_grid.add_child(_make_row_label("Gameplay Tempo [F1-F3]"))
	_tempo_opt = OptionButton.new()
	_tempo_opt.add_item("A: Fast Arcade", 0)
	_tempo_opt.add_item("B: Balanced (Recommended)", 1)
	_tempo_opt.add_item("C: Deliberate", 2)
	_tempo_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tempo_opt.item_selected.connect(func(idx: int) -> void: _apply_setting("gameplay_tempo", idx))
	gp_grid.add_child(_tempo_opt)

	# --- SECTION 3: AUDIO & CONTROLS ---
	var aud_v := _make_section(root_v, "dash", "AUDIO & CONTROLS")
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

	# Quit row
	var bottom_row := CenterContainer.new()
	root_v.add_child(bottom_row)

	var quit_btn := _make_button("QUIT TO DESKTOP", COL_RED, Vector2(240, 42), 15)
	quit_btn.pressed.connect(func() -> void: quit_requested.emit())
	bottom_row.add_child(quit_btn)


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
	lbl.custom_minimum_size = Vector2(210, 0)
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


func _make_button(label_text: String, accent: Color, min_size: Vector2, font_size: int) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = min_size
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", COL_TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_focus_color", Color.WHITE)
	btn.add_theme_stylebox_override("normal", _make_panel_style(Color(0.08, 0.12, 0.22, 0.96), accent, 9, 2, 14, 6, 4))
	btn.add_theme_stylebox_override("hover", _make_panel_style(accent.darkened(0.50), accent.lightened(0.22), 9, 2, 14, 6, 5))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(accent.darkened(0.32), Color.WHITE, 9, 2, 14, 6, 2))
	btn.add_theme_stylebox_override("focus", _make_panel_style(accent.darkened(0.58), Color.WHITE, 9, 3, 14, 6, 5))
	return btn
