extends SceneTree

const Launcher := preload("res://game/launcher.tscn")
const Civs := preload("res://data/civilizations.gd")
const Directory := preload("res://net/lobby_directory.gd")
const Prefs := preload("res://net/preferences.gd")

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
		var game = launcher.arena.skirmish
		var hud = game.hud
		game.set_process(false)
		var home = game._actor_of_kind("keep", 0)
		var enemy = game._actor_of_kind("keep", 1)
		_check(game.screen_center(home.id).y > viewport.size.y * 0.5 and game.screen_center(enemy.id).y < viewport.size.y * 0.5,
			"Both Keeps opened on the expected sides for " + civ)
		game._select([])
		_button(hud, "Build").pressed.emit()
		await _frames()
		if civ == "teutons":
			for button in hud._rail.get_children():
				rail_positions[button.text] = button.get_global_rect()
		for button in hud._rail.get_children():
			_contained(button, viewport)
			_check(rail_positions[button.text].is_equal_approx(button.get_global_rect()), "Rail shifted for " + civ)
		for caption in ["Select", "Build", "Keep", "Idle", "Army", "Econ", "Military", "Walls", "Towers"]:
			_contained(_button(hud, caption), viewport)
		for control in [hud._top, hud._minimap, hud._context, hud._shortcuts]:
			_contained(control, viewport)
		_check(not hud._top.get_global_rect().intersects(hud._minimap.get_global_rect()), "Resources overlap minimap.")
		_check(not hud._thumb.get_global_rect().intersects(hud._context.get_global_rect()), "Drawer overlaps rail.")
		if hud._beacon_panel:
			_contained(hud._beacon_panel, viewport)
			_check(not hud._beacon_panel.get_global_rect().intersects(hud._minimap.get_global_rect()), "Beacons overlap minimap.")
		_check(hud._skin.texture("crest") != null and hud._skin.model("house") != null, "Missing civilization art.")
		_check(hud._skin.style("frame").texture.resource_path.contains("/" + civ + "/"), "Wrong civilization frame.")
		if civ == "teutons":
			_button(hud, "Build").pressed.emit()
			await _frames()
			await _save("battlefield-opening")
			_button(hud, "Build").pressed.emit()
		_button(hud, "Military").pressed.emit()
		for name in ["barracks", "shooting_range", "shipyard"]:
			_contained(hud._body.find_child(name, true, false), viewport)
		_button(hud, "Towers").pressed.emit()
		if not _output.is_empty():
			game.camera.frame(home.position.lerp(enemy.position, 0.05), 61.0, true)
		await _frames()
		await _save("build-" + civ)
		if civ == "teutons":
			_minimap_jump(game)
			_check_squads(game)
			await _placement(game)
	if _failures == 0:
		print("Portrait HUD checks passed (layout, four skins, squads, minimap, blueprint and worker feedback).")
	quit(1 if _failures else 0)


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
	_button(hud, "Econ").pressed.emit()
	hud._body.find_child("house", true, false).pressed.emit()
	var at := Vector2i.ZERO
	var found := false
	for x in range(-25, -34, -1):
		for z in range(-11, 7):
			at = Vector2i(x, z)
			if game.world.preview(0, "house", at, at).valid:
				found = true
				break
		if found:
			break
	_check(found, "No open house tile was available.")
	if not found:
		return
	var screen: Vector2 = game.camera.unproject_position(game.map.ground_position(Vector2(at)))
	game.camera.drag_started.emit(screen)
	game.camera.drag_finished.emit(screen, false)
	await _frames()
	_check(game.plan.valid and not hud._confirm.disabled, "Valid blueprint could not be confirmed.")
	_check(game.battle._ghost != null, "Blueprint had no model ghost.")
	game.toggle_chain()
	await _save("house-blueprint")
	for actor in game.world.actors.values():
		if actor.faction == 0 and actor.kind == "peasant":
			actor.carrier = -1
	game._update_plan()
	hud.refresh()
	_check(hud._confirm.disabled and game.plan.reason == "No available Peasant", "Unavailable builder was not reported.")
	_button(hud, "✕").pressed.emit()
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
