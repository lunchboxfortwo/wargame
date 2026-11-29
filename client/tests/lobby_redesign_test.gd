extends SceneTree

const Launcher := preload("res://game/launcher.tscn")

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var launcher = Launcher.instantiate()
	root.add_child(launcher)
	var menu = launcher.menu
	for frame in 4:
		await process_frame
	_swipe_map(menu)
	var stage = menu._shade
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
	var touch := InputEventScreenTouch.new()
	touch.position = start
	touch.pressed = true
	root.push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	drag.relative = Vector2(-150, 0)
	drag.position = start + drag.relative
	root.push_input(drag, true)
	touch = InputEventScreenTouch.new()
	touch.position = drag.position
	root.push_input(touch, true)
	_check(strip.scroll_horizontal > 0 and menu.launcher.settings.map == "archipelago_river",
		"Swiping must scroll the map list without selecting a card.")
	touch.position = card.get_global_rect().get_center()
	touch.pressed = true
	root.push_input(touch, true)
	touch.pressed = false
	root.push_input(touch, true)
	_check(menu.launcher.arena.map_id == "twin_castles", "Tapping a scrolled map must open its preview.")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1
