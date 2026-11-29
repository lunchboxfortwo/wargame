extends SceneTree

const Launcher := preload("res://game/launcher.tscn")
const Civs := preload("res://data/civilizations.gd")
const Directory := preload("res://net/lobby_directory.gd")
const Prefs := preload("res://net/preferences.gd")
const Audio := preload("res://audio/sfx.gd")
const RANGE_COST := preload("res://data/roster.gd").BUILDINGS["shooting_range"].cost
const HOT_BUTTONS := ["Select", "Build", "Idle", "Army", "Keep"]
const ORDERS := ["Attack-Move", "Hold", "Stop"]

var _failures := 0
var _output := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_output = args[0]
		if DirAccess.make_dir_recursive_absolute(_output) != OK:
			printerr("Could not create screenshot directory.")
			quit(1)
			return
	var launcher = Launcher.instantiate()
	root.add_child(launcher)
	await _frames()
	_check(Audio._service()._track == "menu", "Setup did not request menu music.")
	var viewport := root.get_visible_rect()
	_check(viewport.size.aspect() < 1.0, "The game canvas is portrait.")
	_contained(launcher.menu._panel, viewport)
	_contained(_button(launcher.menu, "Start Match"), viewport)
	_contained(_button(launcher.menu, "Online Lobbies"), viewport)
	await _save("skirmish-setup")
	if args.size() > 1:
		Prefs.save_online("Player", args[1])
		var room := await Directory.create_room(launcher, args[1], {
			"hostName": "Harbor", "mapId": "archipelago_river", "gameSpeed": "normal", "botCount": 0})
		_check(room.has("room"), "Could not create the screenshot's lobby.")
	launcher.show_online()
	_check(Audio._service()._track == "menu", "Lobby did not retain menu music.")
	if args.size() > 1:
		var deadline := Time.get_ticks_msec() + 5000
		while launcher.online._listed.is_empty() and Time.get_ticks_msec() < deadline:
			await process_frame
		_check(not launcher.online._listed.is_empty(), "Lobby browser did not list the live room.")
	await _frames()
	_contained(launcher.online._panel, viewport)
	_contained(launcher.online._server, viewport)
	_contained(_button(launcher.online, "Create Lobby"), viewport)
	await _save("online-lobbies")
	launcher.show_setup()

	var rail_positions := {}
	for civ: String in Civs.IDS:
		launcher.settings.player = civ
		launcher.settings.map = "three_beacons" if civ == "vikings" else "archipelago_river"
		launcher.start_match()
		_check(Audio._service()._track == "battle", "Match did not request battle music.")
		var game = launcher.arena.skirmish
		var hud = game.hud
		game.set_process(false)
		var home = game._actor_of_kind("keep", 0)
		var enemy = game._actor_of_kind("keep", 1)
		_check(game.screen_center(home.id).y > viewport.size.y * 0.5 and game.screen_center(enemy.id).y < viewport.size.y * 0.5,
			"Both Keeps opened on the expected sides for " + civ)
		game._select([])
		await _frames()
		_check_rail(hud, HOT_BUTTONS, viewport)
		if civ == "teutons":
			if not _output.is_empty():
				game.camera.frame(home.position + Vector2(4, 2), 44.0, true)
			await _save("battlefield-glyph-rail")

		hud._build_button.pressed.emit()
		await _frames()
		if civ == "teutons":
			for button in hud._rail.get_children():
				rail_positions[button.name] = button.get_global_rect()
		for button in hud._rail.get_children():
			if button.visible:
				_check(rail_positions[button.name].is_equal_approx(button.get_global_rect()), "Rail shifted for " + civ)
		for caption in ["Econ", "Military", "Walls", "Towers"]:
			_contained(_button(hud, caption), viewport)
		for control in [hud._top, hud._minimap, hud._context, hud._shortcuts]:
			_contained(control, viewport)
		_check(not hud._top.get_global_rect().intersects(hud._minimap.get_global_rect()), "Resources overlap minimap.")
		_check_rail(hud, HOT_BUTTONS, viewport)
		_check(hud._context.size.y < viewport.size.y * 0.35 and is_equal_approx(hud._context.get_global_rect().end.y,
			hud._rail.get_global_rect().end.y), "Build tray grew beyond its content or left the bottom edge.")
		if hud._beacon_panel:
			_contained(hud._beacon_panel, viewport)
			_check(not hud._beacon_panel.get_global_rect().intersects(hud._minimap.get_global_rect()), "Beacons overlap minimap.")
		_check(hud._skin.texture("crest") != null and hud._skin.model("house") != null, "Missing civilization art.")
		_check(hud._skin.style("frame").texture.resource_path.contains("/" + civ + "/"), "Wrong civilization frame.")
		_button(hud, "Military").pressed.emit()
		await _frames()
		var scroller := hud._body.find_child("BuildingCards", true, false) as ScrollContainer
		_contained(scroller, viewport)
		var scrollbar := scroller.get_h_scroll_bar()
		_check(scroller.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_AUTO
			and scroller.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED
			and scrollbar.visible and scrollbar.max_value > scrollbar.page, "Military cards must overflow horizontally.")
		var range_card := scroller.find_child("shooting_range", true, false) as Button
		_check(range_card.size.x >= 150 and scroller.get_global_rect().encloses(range_card.get_global_rect()),
			"Shooting Range card was too narrow or clipped at the default scroll position.")
		var shipyard := scroller.find_child("shipyard", true, false) as Button
		_check(shipyard.get_global_rect().end.x > scroller.get_global_rect().end.x, "Shipyard must extend past the right edge.")
		if civ == "teutons":
			await _save("military-build-tray")
			_build_feedback(game)
			_minimap_jump(game)
			_check_squads(game)
			if not _output.is_empty():
				game.camera.frame(home.position + Vector2(3, 2), 35.0, true)
			await _frames()
			_check_rail(hud, ORDERS + HOT_BUTTONS, viewport)
			for button in hud._rail.get_children():
				if button.name in HOT_BUTTONS:
					_check(rail_positions[button.name].is_equal_approx(button.get_global_rect()),
						"Selecting units shifted a primary hot button.")
			await _save("selected-unit-orders")
			await _placement(game)
	launcher.show_setup()
	_check(Audio._service()._track == "menu", "Leaving a match did not restore menu music.")
	Audio.play_music("")
	if not _output.is_empty():
		await create_timer(0.1).timeout
	if _failures == 0:
		print("Portrait HUD checks passed (glyph rail, build strip, placement feedback, squads, minimap and four skins).")
	quit(1 if _failures else 0)


func _check_rail(hud, expected: Array, viewport: Rect2) -> void:
	var rail: Rect2 = hud._rail.get_global_rect()
	var safe: Rect2 = hud.safe_area(root, root).grow(-10)
	_contained(hud._rail, viewport)
	_check(is_equal_approx(rail.end.x, safe.end.x) and is_equal_approx(rail.end.y, safe.end.y),
		"Hot buttons must sit against the lower-right safe edge.")
	for panel in [hud._minimap, hud._shortcuts, hud._context]:
		_check(not panel.visible or not rail.intersects(panel.get_global_rect()), "Hot buttons overlap a HUD panel.")
	var visible_buttons := []
	var previous_bottom := rail.position.y
	for button: Button in hud._rail.get_children():
		if not button.visible:
			continue
		visible_buttons.append(str(button.name))
		var rect := button.get_global_rect()
		_check(rect.position.y >= previous_bottom and is_equal_approx(rect.end.x, rail.end.x),
			"Hot buttons must be stacked without overlap.")
		previous_bottom = rect.end.y
		_check(button.text.is_empty(), "Hot button has visible text.")
		for label: Label in button.find_children("*", "Label", true, false):
			_check(button.name == "Idle" and label.text.is_valid_int(), "Only the Idle count may display text.")
	_check(visible_buttons == expected, "The wrong hot buttons were visible.")


func _build_feedback(game) -> void:
	var hud = game.hud
	var stable := hud._body.find_child("stable", true, false) as Button
	var at := stable.get_global_rect().get_center()
	_tap(at)
	_check(hud._build_notice.text.contains("Requires Castle Tier II") and game.placement_kind.is_empty()
		and not hud._build_notice_timer.is_stopped(), "Tier-locked tile did not explain its requirement.")
	var stock: Dictionary = game.world.stock(0)
	var wood: int = stock.Wood
	stock.Wood = 0
	var range_card := hud._body.find_child("shooting_range", true, false) as Button
	_tap(range_card.get_global_rect().get_center())
	var shortfall := "Need %d Wood more" % RANGE_COST.Wood
	_check(hud._build_notice.text.contains(shortfall) and game.placement_kind.is_empty(),
		"Unaffordable tile did not show how much Wood was missing.")
	stock.Wood = wood
	hud._build_notice_timer.timeout.emit()
	_check(not hud._build_notice.text.contains(shortfall), "The build notice did not clear.")
	game.back()


func _tap(at: Vector2) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = at
	touch.pressed = true
	root.push_input(touch, true)
	touch.pressed = false
	root.push_input(touch, true)


func _minimap_jump(game) -> void:
	var minimap = game.hud._minimap
	var before: Vector2 = game.camera._target
	var point := Vector2(29, 1)
	var touch := InputEventScreenTouch.new()
	touch.position = minimap.position + minimap._to_plot(point)
	touch.pressed = true
	root.push_input(touch, true)
	touch.pressed = false
	root.push_input(touch, true)
	_check(game.camera._target.distance_to(point) < 1.0 and game.camera._target.distance_to(before) > 10.0,
		"Minimap tap did not jump to the selected world position.")


func _check_squads(game) -> void:
	game.select_squad(0)
	var first: Array = game.selected.duplicate()
	game.select_squad(1)
	_check(not first.is_empty() and not game.selected.is_empty() and game.selected.all(func(id): return id not in first),
		"Quick squads did not split the army.")
	game.filter_units("spearman")
	_check(game.primary_actor().kind == "spearman" and game.selection_is_same_kind(),
		"A unit filter did not pick the requested type.")


func _placement(game) -> void:
	game.camera.frame(Vector2(-23, -4), 49.0, true)
	game.open_menu("build")
	var hud = game.hud
	_button(hud, "Military").pressed.emit()
	hud._body.find_child("shooting_range", true, false).pressed.emit()
	await _frames()
	_check(hud._title.text == "Shooting Range" and hud._detail.text.contains("%d Wood + %d Metal" % [RANGE_COST.Wood, RANGE_COST.Metal])
		and hud._detail.text.contains("Tap or drag"), "Placement did not immediately explain cost and positioning.")
	_check_rail(hud, HOT_BUTTONS, root.get_visible_rect())
	for button in [hud._confirm, _button(hud, "✕")]:
		_contained(button, root.get_visible_rect())
		_check(not button.get_global_rect().intersects(hud._rail.get_global_rect()), "Placement button overlaps the rail.")
	var at := Vector2i.ZERO
	var found := false
	var home: Vector2i = Vector2i(game._actor_of_kind("keep", 0).position.round())
	for x in range(home.x - 11, home.x + 12):
		for z in range(home.y - 11, home.y + 12):
			at = Vector2i(x, z)
			if game.world.preview(0, "shooting_range", at, at).valid:
				found = true
				break
		if found:
			break
	_check(found, "No open Shooting Range tile was available.")
	if not found:
		return
	game.camera.frame(Vector2(at), 49.0, true)
	var screen: Vector2 = game.camera.unproject_position(game.map.ground_position(Vector2(at)))
	_tap(screen)
	await _frames()
	_check(game.plan.valid and not hud._confirm.disabled, "Valid blueprint could not be confirmed.")
	_check(game.battle._ghost != null, "Blueprint had no model ghost.")
	var carrier_ids := {}
	for actor in game.world.actors.values():
		if actor.faction == 0 and actor.kind == "peasant":
			carrier_ids[actor.id] = actor.carrier
			actor.carrier = -1
	game._update_plan()
	hud.refresh()
	_check(hud._confirm.disabled and game.plan.get("reason") == "No available Peasant", "Unavailable builder was not reported.")
	for id in carrier_ids:
		game.world.actors[id].carrier = carrier_ids[id]
	_tap(screen)
	game.toggle_chain()
	var before: Dictionary = game.world.stock(0).duplicate()
	_tap(hud._confirm.get_global_rect().get_center())
	var after: Dictionary = game.world.stock(0)
	_check(after.Wood == before.Wood - RANGE_COST.Wood and after.Metal == before.Metal - RANGE_COST.Metal
		and game.placement_kind == "shooting_range",
		"Shooting Range did not confirm by touch and keep Chain active.")
	_tap(_button(hud, "✕").get_global_rect().get_center())
	_check(game.plan.is_empty() and game.placement_kind.is_empty(), "Cancel did not clear the ghost.")


func _frames() -> void:
	for frame in 5:
		await process_frame


func _save(name: String) -> void:
	if _output.is_empty():
		return
	await RenderingServer.frame_post_draw
	var target := _output.path_join(name + ".png")
	_check(root.get_texture().get_image().save_png(target) == OK, "Could not save " + target)
	print("Saved ", target)


func _button(parent: Node, text: String) -> Button:
	for child: Button in parent.find_children("*", "Button", true, false):
		if child.text == text and child.is_visible_in_tree():
			return child
	return null


func _contained(control: Control, viewport: Rect2) -> void:
	_check(control != null and viewport.grow(1).encloses(control.get_global_rect()),
		"Portrait control overflows: " + str(control) + (" " + str(control.get_global_rect()) if control else ""))


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
