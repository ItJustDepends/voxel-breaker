class_name SettingsMenu
extends CanvasLayer

const Club := preload("res://scripts/ui/clubhouse.gd")

## Steam Deck (1280x800) & Desktop pause/settings overlay bound to SettingsManager.
## Styled to match Voxel Slugger's beveled dark-slate workshop theme with custom
## IconFactory section icons and clean grouped cards.

const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const SettingsManagerScript := preload("res://scripts/steam/settings_manager.gd")
const InputRebindScript := preload("res://scripts/steam/input_rebind_manager.gd")
const ReleaseConfigScript := preload("res://scripts/config/release_config.gd")
const SaveManagerScript := preload("res://scripts/incremental/save_manager.gd")

signal resume_requested
signal restart_requested
signal quit_requested
signal hide_contract_offers_toggled(hidden: bool)
signal damage_density_changed(density: int)
signal camera_shake_changed(scale: float)
signal debris_density_changed(val: float)
signal flash_intensity_changed(val: float)
signal background_perf_toggled(enabled: bool)
signal colorblind_toggled(enabled: bool)
signal cinematics_toggled(enabled: bool)
signal cosmetic_trail_selected(trail_id: String)
signal save_export_requested
signal save_import_confirmed(encoded: String)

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
var _density_opt: OptionButton
var _tempo_opt: OptionButton
var _hide_contracts_chk: CheckButton
var _dmg_density_opt: OptionButton
var _colorblind_chk: CheckButton
var _cinematics_chk: CheckButton
var _shake_slider: HSlider
var _shake_pct: Label
var _debris_slider: HSlider
var _debris_pct: Label
var _flash_slider: HSlider
var _flash_pct: Label
var _bg_perf_chk: CheckButton
var _trail_btns: Dictionary = {} # trail_id -> Button
var _save_io_input: LineEdit
var _save_io_status: Label
var _save_import_btn: Button
var _validated_import_str: String = ""
var _master_slider: HSlider
var _master_pct: Label
var _sfx_slider: HSlider
var _sfx_pct: Label
var _music_slider: HSlider
var _music_pct: Label
var _rumble_chk: CheckButton
var _lang_opt: OptionButton
var _lang_lbl: Label
var _quit_btn: Button
var _reset_binds_btn: Button
var _rebind_rows: Dictionary = {} # action -> {"kb": Button, "joy": Button}
var _rebinding_action: String = ""
var _rebinding_joy: bool = false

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
	_resume_btn.text = tr("UI_BACK") if title else tr("UI_RESUME")
	_heading.text = "CLUBHOUSE" if title else "PAUSED"
	_restart.visible = not title
	_rebinding_action = ""
	if sim != null:
		var e = sim.economy
		var values := [str(sim.score), str(sim.high_score), "x%d" % sim.max_combo, str(e.highest_stage_cleared), NumberFormat.fmt(e.run_scrap), NumberFormat.fmt(e.lifetime_scrap), str(e.total_ascensions), str(e.total_permits_earned)]
		for i: int in range(values.size()):
			_stats[i].text = values[i]
		sync_m4_economy(e)
	select_page(0)
	_is_open = true
	visible = true
	if _backdrop != null:
		_backdrop.visible = true
	_sync_from_manager()
	_refresh_localized_texts()
	if _resume_btn != null:
		_resume_btn.call_deferred("grab_focus")


func close_menu() -> void:
	_rebinding_action = ""
	_is_open = false
	visible = false
	if _backdrop != null:
		_backdrop.visible = false


func _input(event: InputEvent) -> void:
	if not _is_open or _rebinding_action.is_empty():
		return
	var mgr := _get_manager()
	if mgr == null or mgr.rebind_manager == null:
		_rebinding_action = ""
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		if ke.keycode == KEY_ESCAPE:
			_rebinding_action = ""
			_refresh_rebind_rows()
			get_viewport().set_input_as_handled()
			return
		if not _rebinding_joy:
			mgr.rebind_manager.rebind_key(_rebinding_action, ke.keycode)
			mgr.save_input_bindings()
			_rebinding_action = ""
			_refresh_rebind_rows()
			get_viewport().set_input_as_handled()
	elif not _rebinding_joy and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			mgr.rebind_manager.rebind_mouse(_rebinding_action, mb.button_index)
			mgr.save_input_bindings()
			_rebinding_action = ""
			_refresh_rebind_rows()
			get_viewport().set_input_as_handled()
	elif _rebinding_joy and event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed:
			mgr.rebind_manager.rebind_joypad(_rebinding_action, jb.button_index)
			mgr.save_input_bindings()
			_rebinding_action = ""
			_refresh_rebind_rows()
			get_viewport().set_input_as_handled()


func set_hide_contract_offers(hidden: bool) -> void:
	if _hide_contracts_chk == null:
		return
	_syncing_ui = true
	_hide_contracts_chk.button_pressed = hidden
	_syncing_ui = false


func sync_m4_economy(econ: Object) -> void:
	if econ == null:
		return
	_syncing_ui = true
	if _hide_contracts_chk != null and "hide_contract_offers" in econ:
		_hide_contracts_chk.button_pressed = bool(econ.get("hide_contract_offers"))
	if _dmg_density_opt != null and "damage_number_density" in econ:
		_dmg_density_opt.selected = clampi(int(econ.get("damage_number_density")), 0, 2)
	if _colorblind_chk != null and "colorblind_mode" in econ:
		_colorblind_chk.button_pressed = bool(econ.get("colorblind_mode"))
	if _cinematics_chk != null and "cinematics_enabled" in econ:
		_cinematics_chk.button_pressed = bool(econ.get("cinematics_enabled"))
	if _shake_slider != null and "camera_shake_scale" in econ:
		var sc: float = clampf(float(econ.get("camera_shake_scale")), 0.0, 1.0)
		_shake_slider.value = sc
		_shake_pct.text = "%d%%" % int(round(sc * 100.0))
	_syncing_ui = false
	_refresh_trail_buttons(econ)


func set_export_result(encoded: String) -> void:
	if _save_io_input != null:
		_save_io_input.text = encoded
	if _save_io_status != null:
		_save_io_status.text = "Exported SHA-256 save (%d chars) & copied to clipboard!" % encoded.length()
		_save_io_status.add_theme_color_override("font_color", Color(0.28, 0.95, 0.56, 1.0))


func set_import_status(ok: bool, msg: String) -> void:
	if _save_io_status != null:
		_save_io_status.text = msg
		_save_io_status.add_theme_color_override("font_color", Color(0.28, 0.95, 0.56, 1.0) if ok else COL_RED)
	if _save_import_btn != null and ok:
		_save_import_btn.disabled = true
		_validated_import_str = ""


func _refresh_trail_buttons(econ: EconomyStateScript) -> void:
	if econ == null or _trail_btns.is_empty():
		return
	var active_id: String = econ.cosmetic_trail_id
	for tdef: Dictionary in BalanceConfigScript.COSMETIC_TRAILS:
		var tid: String = str(tdef["id"])
		if not _trail_btns.has(tid):
			continue
		var btn: Button = _trail_btns[tid]
		var unlocked: bool = true if tid == "default" else econ.is_trail_unlocked(tid)
		var equipped: bool = (tid == active_id)
		var label_name: String = str(tdef.get("name", tid))
		var unlock_hint: String = str(tdef.get("unlock_hint", ""))
		btn.disabled = not unlocked
		if equipped:
			btn.text = "✓ %s\nEQUIPPED" % label_name
			btn.add_theme_color_override("font_color", Club.GOLD)
		elif unlocked:
			btn.text = "%s\nClick to equip" % label_name
			btn.add_theme_color_override("font_color", Club.trail_accent(tid))
		else:
			btn.text = "🔒 %s\n%s" % [label_name, unlock_hint]
			btn.add_theme_color_override("font_color", COL_MUTED)


func _get_manager() -> SettingsManagerScript:
	return get_node_or_null("/root/SettingsManager") as SettingsManagerScript


func _sync_from_manager() -> void:
	var mgr := _get_manager()
	if mgr == null:
		return
	var cfg: Dictionary = mgr.get_settings()
	_syncing_ui = true

	_window_opt.selected = clampi(int(cfg.get("window_mode", 0)), 0, 2)
	_vsync_chk.button_pressed = bool(cfg.get("vsync", true))

	var cap := int(cfg.get("fps_cap", 0))
	var cap_idx := FPS_CAPS.find(cap)
	_fps_opt.selected = cap_idx if cap_idx >= 0 else 0

	_bloom_chk.button_pressed = bool(cfg.get("bloom_enabled", true))
	_ssao_chk.button_pressed = bool(cfg.get("ssao_enabled", true))
	_shadow_opt.selected = clampi(int(cfg.get("shadow_quality", 2)), 0, 2)
	if _bg_perf_chk != null:
		_bg_perf_chk.button_pressed = bool(cfg.get("background_perf_mode", true))
	if _debris_slider != null:
		var dd: float = clampf(float(cfg.get("debris_density", 1.0)), 0.25, 1.0)
		_debris_slider.value = dd
		_debris_pct.text = "%d%%" % int(round(dd * 100.0))
	if _flash_slider != null:
		var fi: float = clampf(float(cfg.get("flash_intensity", 1.0)), 0.0, 1.0)
		_flash_slider.value = fi
		_flash_pct.text = "%d%%" % int(round(fi * 100.0))
	if _density_opt != null:
		_density_opt.selected = clampi(int(cfg.get("hud_density", 1)), 0, 3)
	if _tempo_opt != null:
		_tempo_opt.selected = clampi(int(cfg.get("gameplay_tempo", 1)), 0, 2)

	var m_vol := clampf(float(cfg.get("master_vol", 0.85)), 0.0, 1.0)
	_master_slider.value = m_vol
	_master_pct.text = "%d%%" % int(round(m_vol * 100.0))

	var s_vol := clampf(float(cfg.get("sfx_vol", 0.85)), 0.0, 1.0)
	_sfx_slider.value = s_vol
	_sfx_pct.text = "%d%%" % int(round(s_vol * 100.0))

	var mu_vol := clampf(float(cfg.get("music_vol", 0.65)), 0.0, 1.0)
	_music_slider.value = mu_vol
	_music_pct.text = "%d%%" % int(round(mu_vol * 100.0))

	_rumble_chk.button_pressed = bool(cfg.get("rumble_enabled", true))

	_motion.button_pressed = bool(cfg.get("reduce_menu_motion", false))
	if _lang_opt != null:
		var cur_lang: String = ReleaseConfigScript.sanitize_locale(str(cfg.get("language", "en")))
		var l_idx: int = ReleaseConfigScript.SUPPORTED_LOCALES.find(cur_lang)
		_lang_opt.selected = l_idx if l_idx >= 0 else 0
	_syncing_ui = false
	_refresh_rebind_rows()
	_refresh_localized_texts()


func _refresh_localized_texts() -> void:
	if _tabs.size() >= 2:
		_tabs[0].text = tr("UI_SETTINGS")
		_tabs[1].text = tr("UI_CONTROLS")
	if _lang_lbl != null:
		_lang_lbl.text = tr("UI_LANGUAGE")
	if _reset_binds_btn != null:
		_reset_binds_btn.text = tr("UI_RESET_CONTROLS")
	if _quit_btn != null:
		_quit_btn.text = tr("UI_QUIT")


func _refresh_rebind_rows() -> void:
	var mgr := _get_manager()
	if mgr == null or mgr.rebind_manager == null:
		return
	for act: String in _rebind_rows.keys():
		var ref: Dictionary = _rebind_rows[act]
		var kb_btn: Button = ref["kb"]
		var joy_btn: Button = ref["joy"]
		if _rebinding_action == act and not _rebinding_joy:
			kb_btn.text = tr("UI_PRESS_KEY")
		else:
			kb_btn.text = mgr.rebind_manager.get_action_key_label(act)
		if _rebinding_action == act and _rebinding_joy:
			joy_btn.text = tr("UI_PRESS_KEY")
		else:
			joy_btn.text = mgr.rebind_manager.get_action_joy_label(act)


func _apply_setting(key: String, value: Variant) -> void:
	if _syncing_ui:
		return
	var mgr := _get_manager()
	if mgr != null:
		mgr.set_setting(key, value, true)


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
	for title: String in ["Settings", "Controls", "Projectiles", "Player stats", "Trails & Save"]:
		var btn := Club.button(title, Vector2(0, 42), 15)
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
	_build_display_section(left)
	_build_gameplay_section(right)
	_build_audio_section(right)
	_style_settings_controls(body)
	_build_guide(root_v)
	_build_footer(root_v)
	select_page(0)


func _build_display_section(left: VBoxContainer) -> void:
	var gfx_v := _make_section(left, "upg_expand", "DISPLAY & PERFORMANCE")
	var gfx_grid := GridContainer.new()
	gfx_grid.columns = 2
	gfx_grid.add_theme_constant_override("h_separation", 18)
	gfx_grid.add_theme_constant_override("v_separation", 4)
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

	gfx_grid.add_child(_make_row_label("Background Perf (15 FPS)"))
	_bg_perf_chk = CheckButton.new()
	_bg_perf_chk.button_pressed = true
	_bg_perf_chk.toggled.connect(func(on: bool) -> void:
		_apply_setting("background_perf_mode", on)
		if not _syncing_ui:
			background_perf_toggled.emit(on)
	)
	gfx_grid.add_child(_bg_perf_chk)

	var vfx_v := _make_section(left, "ball_fire", "VFX & CLARITY")
	var vfx_grid := GridContainer.new()
	vfx_grid.columns = 2
	vfx_grid.add_theme_constant_override("h_separation", 18)
	vfx_grid.add_theme_constant_override("v_separation", 4)
	vfx_v.add_child(vfx_grid)

	vfx_grid.add_child(_make_row_label("Debris Density"))
	var deb_row := _make_pct_slider_row(0.25, 1.0, 0.05, 1.0)
	_debris_slider = deb_row["slider"]
	_debris_pct = deb_row["pct"]
	_debris_slider.value_changed.connect(func(val: float) -> void:
		_debris_pct.text = "%d%%" % int(round(val * 100.0))
		_apply_setting("debris_density", val)
		if not _syncing_ui:
			debris_density_changed.emit(val)
	)
	vfx_grid.add_child(deb_row["row"])

	vfx_grid.add_child(_make_row_label("Impact Flashes"))
	var fl_row := _make_pct_slider_row(0.0, 1.0, 0.05, 1.0)
	_flash_slider = fl_row["slider"]
	_flash_pct = fl_row["pct"]
	_flash_slider.value_changed.connect(func(val: float) -> void:
		_flash_pct.text = "%d%%" % int(round(val * 100.0))
		_apply_setting("flash_intensity", val)
		if not _syncing_ui:
			flash_intensity_changed.emit(val)
	)
	vfx_grid.add_child(fl_row["row"])

	vfx_grid.add_child(_make_row_label("Screen Shake"))
	var sh_row := _make_pct_slider_row(0.0, 1.0, 0.05, 1.0)
	_shake_slider = sh_row["slider"]
	_shake_pct = sh_row["pct"]
	_shake_slider.value_changed.connect(func(val: float) -> void:
		_shake_pct.text = "%d%%" % int(round(val * 100.0))
		if not _syncing_ui:
			camera_shake_changed.emit(val)
	)
	vfx_grid.add_child(sh_row["row"])

	vfx_grid.add_child(_make_row_label("Damage Numbers"))
	_dmg_density_opt = OptionButton.new()
	_dmg_density_opt.add_item("Off", 0)
	_dmg_density_opt.add_item("Compact", 1)
	_dmg_density_opt.add_item("Full", 2)
	_dmg_density_opt.selected = 2
	_dmg_density_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dmg_density_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing_ui:
			damage_density_changed.emit(clampi(idx, 0, 2))
	)
	vfx_grid.add_child(_dmg_density_opt)


func _make_pct_slider_row(min_v: float, max_v: float, step_v: float, init_v: float) -> Dictionary:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value = init_v
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(sl)
	var pct := _make_label("%d%%" % int(round(init_v * 100.0)), 13, COL_TEXT)
	pct.custom_minimum_size = Vector2(44, 0)
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(pct)
	return {"row": row, "slider": sl, "pct": pct}


func _build_gameplay_section(right: VBoxContainer) -> void:
	var gp_v := _make_section(right, "tempo", "GAMEPLAY & TEMPO")
	var gp_grid := GridContainer.new()
	gp_grid.columns = 2
	gp_grid.add_theme_constant_override("h_separation", 18)
	gp_grid.add_theme_constant_override("v_separation", 4)
	gp_v.add_child(gp_grid)

	gp_grid.add_child(_make_row_label("Gameplay Tempo [F1-F3]"))
	_tempo_opt = OptionButton.new()
	_tempo_opt.add_item("A: Fast Arcade", 0)
	_tempo_opt.add_item("B: Balanced", 1)
	_tempo_opt.add_item("C: Deliberate", 2)
	_tempo_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tempo_opt.item_selected.connect(func(idx: int) -> void: _apply_setting("gameplay_tempo", idx))
	gp_grid.add_child(_tempo_opt)

	gp_grid.add_child(_make_row_label("HUD density"))
	_density_opt = OptionButton.new()
	for style in ["Minimal", "Standard", "Detailed", "Cinematic"]:
		_density_opt.add_item(style)
	_density_opt.selected = 1
	_density_opt.tooltip_text = "Minimal shows essentials. Standard adds prompts. Detailed shows all stats. Cinematic keeps aiming and menus."
	_density_opt.item_selected.connect(func(idx: int) -> void: _apply_setting("hud_density", idx))
	gp_grid.add_child(_density_opt)

	gp_grid.add_child(_make_row_label("Hide Contract Offers"))
	_hide_contracts_chk = CheckButton.new()
	_hide_contracts_chk.text = "Hidden"
	_hide_contracts_chk.toggled.connect(func(on: bool) -> void:
		if not _syncing_ui:
			hide_contract_offers_toggled.emit(on)
	)
	gp_grid.add_child(_hide_contracts_chk)

	gp_grid.add_child(_make_row_label("Colorblind Glyphs"))
	_colorblind_chk = CheckButton.new()
	_colorblind_chk.button_pressed = false
	_colorblind_chk.toggled.connect(func(on: bool) -> void:
		if not _syncing_ui:
			colorblind_toggled.emit(on)
	)
	gp_grid.add_child(_colorblind_chk)

	gp_grid.add_child(_make_row_label("Destruction Cinematics"))
	_cinematics_chk = CheckButton.new()
	_cinematics_chk.button_pressed = true
	_cinematics_chk.toggled.connect(func(on: bool) -> void:
		if not _syncing_ui:
			cinematics_toggled.emit(on)
	)
	gp_grid.add_child(_cinematics_chk)

	_lang_lbl = _make_row_label(tr("UI_LANGUAGE"))
	gp_grid.add_child(_lang_lbl)
	_lang_opt = OptionButton.new()
	for i: int in range(ReleaseConfigScript.SUPPORTED_LOCALES.size()):
		var loc: String = ReleaseConfigScript.SUPPORTED_LOCALES[i]
		_lang_opt.add_item(ReleaseConfigScript.get_locale_label(loc), i)
	_lang_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lang_opt.item_selected.connect(func(idx: int) -> void:
		if _syncing_ui:
			return
		var mgr := _get_manager()
		if mgr != null and idx >= 0 and idx < ReleaseConfigScript.SUPPORTED_LOCALES.size():
			mgr.set_language(ReleaseConfigScript.SUPPORTED_LOCALES[idx], true)
			_refresh_localized_texts()
	)
	gp_grid.add_child(_lang_opt)


func _build_audio_section(right: VBoxContainer) -> void:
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

	aud_grid.add_child(_make_row_label("Music Volume"))
	var music_row := HBoxContainer.new()
	music_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	music_row.add_theme_constant_override("separation", 10)
	aud_grid.add_child(music_row)

	_music_slider = HSlider.new()
	_music_slider.min_value = 0.0
	_music_slider.max_value = 1.0
	_music_slider.step = 0.05
	_music_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_music_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_music_slider.value_changed.connect(func(val: float) -> void:
		_music_pct.text = "%d%%" % int(round(val * 100.0))
		_apply_setting("music_vol", val)
	)
	music_row.add_child(_music_slider)

	_music_pct = _make_label("65%", 14, COL_TEXT)
	_music_pct.custom_minimum_size = Vector2(46, 0)
	_music_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	music_row.add_child(_music_pct)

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


func _style_settings_controls(body: Control) -> void:
	for node: Node in body.find_children("*", "Control", true, false):
		if node is BaseButton or node is HSlider:
			node.add_theme_stylebox_override("focus", Club.focus_ring())
			node.custom_minimum_size.y = 26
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


func _build_footer(root_v: VBoxContainer) -> void:
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	root_v.add_child(footer)
	var hint := Club.label("Esc / B   Back      •      Arrows / D-pad   Navigate", 14, Club.MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(hint)
	_restart = Club.button("Restart stage", Vector2(166, 42), 15)
	_restart.pressed.connect(func() -> void: restart_requested.emit())
	footer.add_child(_restart)
	_quit_btn = Club.button(tr("UI_QUIT"), Vector2(166, 42), 15)
	_quit_btn.add_theme_color_override("font_color", Color("ffa7a1"))
	_quit_btn.pressed.connect(func() -> void: quit_requested.emit())
	footer.add_child(_quit_btn)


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
	_build_controls_page(parent)
	var shots := _page(parent, 3)
	var index := 0
	for data: Array in [
		["League", "Red stitches mark the standard ball."],
		["Ember", "Fire ignites flammable material."],
		["Glacier", "Frost freezes targets for a follow-up hit."],
		["Volt", "Lightning chains through conductors."],
		["Echo", "A smaller copy created by a split."],
		["Meteor", "Gold armor marks a meteor strike."],
		["Mine", "Incoming turret shot. Swing to parry."],
		["Counter", "Cyan fins mark a reflected turret shot."],
		Club.poison_guide_entry(),
		Club.void_guide_entry(),
	]:
		var row := _tile(shots, "")
		var portrait := TextureRect.new()
		if index < 8:
			var tile := AtlasTexture.new()
			tile.atlas = SHOT_ATLAS
			tile.region = Rect2(index % 4 * 128, index / 4 * 128, 128, 128)
			portrait.texture = tile
		else:
			portrait.texture = IconFactoryScript.get_icon("poison" if index == 8 else "void")
			portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.custom_minimum_size = Vector2(54, 54)
		portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(portrait)
		index += 1
		var copy := VBoxContainer.new()
		copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(copy)
		copy.add_child(Club.label(data[0], 16, Club.GOLD))
		var d_lbl := Club.label(data[1], 12, Club.PAPER)
		d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		copy.add_child(d_lbl)
	var stats := _page(parent, 2)
	for text: String in ["Score", "High score", "Best combo this run", "Highest stage cleared", "Run scrap", "Lifetime scrap", "Ascensions", "Permits earned"]:
		var row := _tile(stats, "")
		var key := Club.label(text, 17, Club.MUTED)
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(key)
		var value := Club.label("0", 24, Club.GOLD)
		row.add_child(value)
		_stats.append(value)

	# Page 4: Cosmetic Ball Trails + SHA-256 Save Export / Import
	var m4_page := _page(parent, 1)
	var m4_v := VBoxContainer.new()
	m4_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m4_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	m4_v.add_theme_constant_override("separation", 10)
	m4_page.add_child(m4_v)
	var trail_sec := _make_section(m4_v, "ball_meteor", "COSMETIC BALL TRAILS")
	var trail_row := HBoxContainer.new()
	trail_row.add_theme_constant_override("separation", 8)
	trail_sec.add_child(trail_row)
	_trail_btns.clear()
	for tdef: Dictionary in BalanceConfigScript.COSMETIC_TRAILS:
		var tid: String = str(tdef["id"])
		var tb := Club.button(str(tdef.get("name", tid)), Vector2(0, 56), 12)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(func() -> void: cosmetic_trail_selected.emit(tid))
		trail_row.add_child(tb)
		_trail_btns[tid] = tb

	var save_sec := _make_section(m4_v, "permit", "PORTABLE SAVE EXPORT / IMPORT (SHA-256 SIGNED)")
	_save_io_input = LineEdit.new()
	_save_io_input.placeholder_text = "Click Export or paste a VS1:... save string here to preview & import"
	_save_io_input.custom_minimum_size = Vector2(0, 36)
	save_sec.add_child(_save_io_input)

	var io_btns := HBoxContainer.new()
	io_btns.add_theme_constant_override("separation", 10)
	save_sec.add_child(io_btns)
	var exp_btn := Club.button("Export Save to Clipboard", Vector2(220, 38), 13, true)
	exp_btn.pressed.connect(func() -> void: save_export_requested.emit())
	io_btns.add_child(exp_btn)
	var val_btn := Club.button("Validate & Preview Import", Vector2(220, 38), 13)
	val_btn.pressed.connect(_on_validate_import_pressed)
	io_btns.add_child(val_btn)
	_save_import_btn = Club.button("Confirm Import", Vector2(160, 38), 13)
	_save_import_btn.disabled = true
	_save_import_btn.pressed.connect(func() -> void:
		if not _validated_import_str.is_empty():
			save_import_confirmed.emit(_validated_import_str)
	)
	io_btns.add_child(_save_import_btn)

	_save_io_status = Club.label("Backups rotate automatically (.bak1-.bak3) before any import.", 13, Club.MUTED)
	_save_io_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	save_sec.add_child(_save_io_status)


func _build_controls_page(parent: Control) -> void:
	var controls := _page(parent, 1)
	controls.add_theme_constant_override("v_separation", 4)
	var hdr := _tile(controls, "")
	for txt: String in ["ACTION", "KB + MOUSE (REBIND)", "GAMEPAD (REBIND)"]:
		var l := Club.label(txt, 12, Club.GOLD)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hdr.add_child(l)
	_reset_binds_btn = Club.button(tr("UI_RESET_CONTROLS"), Vector2(148, 26), 11)
	_reset_binds_btn.focus_mode = Control.FOCUS_NONE
	_reset_binds_btn.pressed.connect(func() -> void:
		var mgr := _get_manager()
		if mgr != null and mgr.rebind_manager != null:
			mgr.rebind_manager.reset_all()
			mgr.save_input_bindings()
			_rebinding_action = ""
			_refresh_rebind_rows()
	)
	hdr.add_child(_reset_binds_btn)

	_rebind_rows.clear()
	for act: String in InputRebindScript.MANAGED_ACTIONS:
		var row := _tile(controls, "")
		var nm := Club.label(InputRebindScript.ACTION_LABELS.get(act, act.capitalize()), 12, Club.PAPER)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)
		var kb := Club.button("...", Vector2(190, 24), 11)
		kb.focus_mode = Control.FOCUS_NONE
		kb.pressed.connect(func() -> void:
			_rebinding_action = act
			_rebinding_joy = false
			_refresh_rebind_rows()
		)
		row.add_child(kb)
		var joy := Club.button("...", Vector2(190, 24), 11)
		joy.focus_mode = Control.FOCUS_NONE
		joy.pressed.connect(func() -> void:
			_rebinding_action = act
			_rebinding_joy = true
			_refresh_rebind_rows()
		)
		row.add_child(joy)
		_rebind_rows[act] = {"kb": kb, "joy": joy}

	var tip := _tile(controls, "")
	var tip_l := Club.label("F1-F3 Tempo · F4 Stats · F5 X-Ray · F6 Replay · F7-F10 Panels · F11 Trailer · P Photo · C/V/X Contracts", 11, Club.MUTED)
	tip_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip.add_child(tip_l)


func _on_validate_import_pressed() -> void:
	if _save_io_input == null:
		return
	var raw: String = _save_io_input.text.strip_edges()
	if raw.is_empty() and DisplayServer.get_name() != "headless":
		raw = DisplayServer.clipboard_get().strip_edges()
		_save_io_input.text = raw
	var check: Dictionary = SaveManagerScript.validate_import_string(raw)
	if not bool(check.get("valid", false)):
		_validated_import_str = ""
		_save_import_btn.disabled = true
		set_import_status(false, "Invalid save string (%s). Current save untouched." % str(check.get("reason", "invalid")))
		return
	var prev: Dictionary = check.get("preview", {}) as Dictionary
	_validated_import_str = raw
	_save_import_btn.disabled = false
	_save_io_status.text = "VERIFIED! Stage %d · Lifetime Scrap %s · Permits %d · Ascensions %d — click Confirm Import." % [
		int(prev.get("stage_number", 1)),
		NumberFormat.fmt(float(prev.get("lifetime_scrap", 0.0))),
		int(prev.get("demolition_permits", 0)),
		int(prev.get("total_ascensions", 0)),
	]
	_save_io_status.add_theme_color_override("font_color", COL_CYAN)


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


