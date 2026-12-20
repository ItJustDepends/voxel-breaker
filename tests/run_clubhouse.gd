extends SceneTree

var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func tap(code: JoyButton) -> void:
	for down: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = code
		event.pressed = down
		root.push_input(event)
		await process_frame
	await process_frame


func run() -> void:
	if DisplayServer.get_name() != "headless":
		quit(1)
		return
	root.size = Vector2i(1280, 800)
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var menu = main.settings_menu
	var shop = main.shop_drawer
	var manager = root.get_node("SettingsManager")
	await process_frame
	await process_frame
	await tap(JOY_BUTTON_DPAD_DOWN)
	await tap(JOY_BUTTON_A)
	check(menu.is_open(), "title to clubhouse")
	for i in [0, 1, 2, 3]:
		menu._tabs[i].grab_focus()
		await tap(JOY_BUTTON_A)
		check(menu._pages[i].is_visible_in_tree(), "open page %d" % i)
		check(root.get_visible_rect().encloses(menu._pages[i].get_parent().get_parent().get_global_rect()), "page bounds")
	check(menu._stats[1].text == str(main.sim.high_score), "high score")
	await tap(JOY_BUTTON_B)
	check(not menu.is_open(), "return to title")
	await tap(JOY_BUTTON_A)
	check(main.sim.phase != VoxelTypes.GamePhase.TITLE, "play via controller")
	manager.set_setting("reduce_menu_motion", true, false)
	main.sim.economy.scrap = 1e12
	main.sim.economy.lifetime_scrap = 1e12
	await tap(JOY_BUTTON_Y)
	check(shop.is_open() and shop._slide_t == 1.0, "open with reduced motion")
	await tap(JOY_BUTTON_DPAD_DOWN)
	var first = shop._cards["crew_rookie_batter"]["panel"]
	check(root.gui_get_focus_owner() == first, "reach the first crew card")
	var old: int = main.sim.economy.get_level("crew_rookie_batter")
	await tap(JOY_BUTTON_A)
	check(main.sim.economy.get_level("crew_rookie_batter") == old + 1, "purchase once")
	await tap(JOY_BUTTON_DPAD_RIGHT)
	check(root.gui_get_focus_owner() == shop._cards["crew_pitching_cannon"]["panel"], "second column")
	for i in 4:
		await tap(JOY_BUTTON_DPAD_DOWN)
	check(shop._scroll.scroll_vertical > 0, "scroll to focused card")
	for t in shop._tab_btns:
		shop._tab_btns[t].grab_focus()
		await tap(JOY_BUTTON_A)
		check(shop._active_tab == t, "select %s" % t)
		check(shop._tab_containers[t].size.x <= shop._scroll.size.x, "fit %s" % t)
		check(root.get_visible_rect().encloses(shop._panel.get_global_rect()), "panel bounds")
	await tap(JOY_BUTTON_B)
	check(not shop.is_open() and not shop._root.visible, "close workshop")
	await tap(JOY_BUTTON_START)
	check(menu.is_open() and menu._restart.visible, "pause in play")
	await tap(JOY_BUTTON_B)
	check(not menu.is_open(), "resume")
	main.queue_free()
	await process_frame
	print("Clubhouse failures ", failures)
	quit(1 if failures else 0)
