extends SceneTree

const Launcher := preload("res://game/launcher.tscn")
const Prefs := preload("res://net/preferences.gd")
const LauncherScript := preload("res://game/launcher.gd")

class TestPlugin extends RefCounted:
	var bundled := false
	var launches := 0

	func hasBundledBroodWar() -> bool:
		return bundled

	func openBroodWar() -> void:
		launches += 1


class TestLauncher extends LauncherScript:
	var plugin := TestPlugin.new()

	func _broodwar_plugin() -> Object:
		return plugin

var failures := 0
var map_presses := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var launcher = Launcher.instantiate()
	launcher.set_script(TestLauncher)
	root.add_child(launcher)
	var menu = launcher.menu
	for frame in 4:
		await process_frame
	await _swipe_map(menu)
	var stage = menu._shade
	_check(launcher.broodwar_url(" https://squire:8080/ ") == "https://squire:8080/broodwar/", "Brood War should use the saved lobby host.")
	for invalid_url in ["", "file:///tmp", "http://squire:bad", "http://[::1", "https://squire?q=1"]:
		_check(launcher.broodwar_url(invalid_url).is_empty(), "Brood War must reject an invalid lobby URL.")
	var broodwar: Button
	for button: Button in stage.header.find_children("*", "Button", true, false):
		if button.text == "Brood War":
			broodwar = button
	_check(is_instance_valid(broodwar) and broodwar.is_visible_in_tree(), "Launcher must expose Brood War.")
	if broodwar:
		var had_prefs := FileAccess.file_exists(Prefs.PATH)
		var saved := FileAccess.get_file_as_bytes(Prefs.PATH) if had_prefs else PackedByteArray()
		_check(Prefs.save_online("Player", "file:///tmp") == OK, "Could not set the test lobby URL.")
		launcher.plugin.bundled = true
		broodwar.pressed.emit()
		_check(launcher.plugin.launches == 1 and not stage.settings_sheet.is_visible_in_tree(),
			"Bundled Brood War must open directly without Settings.")
		launcher.plugin.bundled = false
		broodwar.pressed.emit()
		_check(launcher.plugin.launches == 1, "The public build must use the server URL fallback.")
		_check(stage.settings_sheet.is_visible_in_tree() and stage.settings_error.text.contains("Brood War"),
			"Brood War must open Settings with a server URL prompt.")
		if had_prefs:
			_check(FileAccess.open(Prefs.PATH, FileAccess.WRITE).store_buffer(saved), "Could not restore launcher preferences.")
		else:
			_check(DirAccess.remove_absolute(Prefs.PATH) == OK, "Could not remove temporary launcher preferences.")
	stage.cancel_settings()
	stage.open_settings()
	_check(stage.nickname.is_visible_in_tree() and not stage.frame.visible, "Settings must take focus.")
	stage.dismiss()
	menu._seats.player.pressed.emit()
	var picker: Button = menu._groups.player[1]
	_check(picker.is_visible_in_tree(), "Player seat must open the picker.")
	picker.pressed.emit()
	_check(launcher.settings.player == "vikings" and stage.frame.visible, "Picking must update the seat.")
	for card: Button in menu._groups.map:
		_check(card.find_children("*", "TextureRect", true, false)[0].texture != null, "Missing map image.")
	launcher.show_online()
	var browser = launcher.online
	_check(not browser._server.is_visible_in_tree(), "Browser must tuck away identity fields.")
	browser._server.text = ""
	browser._show_create()
	_check(browser._server.is_visible_in_tree() and browser._page == "browser", "Hosting must catch invalid settings.")
	browser._shade.dismiss()
	browser._quick_play()
	_check(launcher.arena.skirmish != null and launcher.online == null, "Quick Play must enter battle.")
	if failures == 0:
		print("Lobby redesign checks passed.")
	quit(1 if failures else 0)


func _swipe_map(menu) -> void:
	var card: Button = menu._groups.map[1]
	var strip: ScrollContainer = card.get_parent().get_parent()
	var start := card.get_global_rect().get_center()
	for choice: Button in menu._groups.map:
		choice.pressed.connect(func(): map_presses += 1)
	_touch_button(start, true)
	var drag := InputEventScreenDrag.new()
	drag.relative = Vector2(-150, 0)
	drag.position = start + drag.relative
	root.push_input(drag, true)
	var motion := InputEventMouseMotion.new()
	motion.device = InputEvent.DEVICE_ID_EMULATION
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = drag.position
	motion.relative = drag.relative
	root.push_input(motion, true)
	await process_frame
	_touch_button(drag.position, false)
	_check(strip.scroll_horizontal > 0 and map_presses == 0, "Swiping must scroll without pressing any card.")
	var center := card.get_global_rect().get_center()
	var before := map_presses
	_touch_button(center, true)
	_touch_button(center, false)
	_check(map_presses == before + 1 and menu.launcher.arena.map_id == "twin_castles",
		"Tapping a scrolled card must select its map exactly once.")
	before = map_presses
	_mouse_button(center, true, 0)
	_mouse_button(center, false, 0)
	_check(map_presses == before + 1, "A physical mouse click must press the card once.")


func _touch_button(at: Vector2, down: bool) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = at
	touch.pressed = down
	root.push_input(touch, true)
	_mouse_button(at, down, InputEvent.DEVICE_ID_EMULATION)


func _mouse_button(at: Vector2, down: bool, device: int) -> void:
	var mouse := InputEventMouseButton.new()
	mouse.device = device
	mouse.position = at
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	mouse.pressed = down
	root.push_input(mouse, true)


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1
