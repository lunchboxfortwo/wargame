extends SceneTree

const Launcher := preload("res://game/launcher.tscn")
const MAP_IDS := ["archipelago_river", "twin_castles", "frostfjord_crossing", "three_beacons", "citadel_of_the_sun"]
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var launcher = Launcher.instantiate()
	root.add_child(launcher)
	await process_frame
	var menu = launcher.menu
	_check(menu._groups.player.size() == 4 and menu._groups.opponent.size() == 4 and menu._groups.map.size() == MAP_IDS.size()
		and menu._groups.difficulty.size() == 3, "Setup does not present all choices.")
	menu._groups.player[2].pressed.emit()
	menu._groups.opponent[0].pressed.emit()
	menu._groups.map[1].pressed.emit()
	menu._groups.difficulty[2].pressed.emit()
	_press(menu, "Start Match")
	await process_frame
	var game = launcher.arena.skirmish
	var world = game.world
	_check(not menu._shade.visible and world.factions[0].civ.keep == "ottoman_keep"
		and world.factions[1].civ.keep == "teuton_keep" and world.controllers[0].difficulty == 2,
		"Setup selections did not reach the match.")
	_check(launcher.arena.map_id == "twin_castles", "Setup selected the wrong map.")
	var scout = game._actor_of_kind("spearman", 0)
	var path: PackedVector2Array = world.grid.path(scout, Vector2(22, 4), 0.0)
	_check(not path.is_empty() and Array(path).any(func(point: Vector2) -> bool: return absf(point.x) < 4.0 and absf(point.y - 1) < 2.25),
		"Twin Castles bridge did not connect the plateaus.")
	_check(not launcher.arena.walkable(Vector2i(0, 1), false, true) and not launcher.arena.walkable(Vector2i(0, 1), true, false),
		"Bridge allowed a construction or naval placement.")
	game.camera.frame(Vector2(0, 1), 24.0, true)
	var bridge := Vector2(0, 1)
	var screen: Vector2 = game.camera.unproject_position(launcher.arena.ground_position(bridge))
	var picked: Vector2 = launcher.arena.pick_ground(screen)
	_check(bridge.distance_to(picked) < 0.5, "Bridge projection and picking diverged.")

	var upgrade: Button = game.hud._upgrade
	_check(upgrade.visible and not upgrade.disabled, "Top-bar upgrade action missing.")
	upgrade.pressed.emit()
	_check(upgrade.text.contains("25s") and upgrade.disabled, "Top bar did not show upgrade progress.")
	for i in 250:
		world.step()
	game.hud.refresh()
	_check(game.hud._upgrade.text.begins_with("Tier II"), "Top bar did not update to Tier II.")
	var bombard = world.spawn("great_turkish_bombard", 0, Vector2(-16, 2))
	game._select([bombard.id])
	_press(game.hud, "Deploy")
	_check(bombard.deploy_state == "deploying" and game.hud._deploy.disabled, "Deploy context action failed.")
	for i in 20:
		world.step()
	game.hud.refresh()
	_press(game.hud, "Pack")
	_check(bombard.deploy_state == "packing", "Pack context action failed.")

	game._actor_of_kind("keep", 1).hp = 0
	game._process(0.15)
	_check(menu._shade.visible and world.match_result == 0 and _has_label(menu, "Victory"), "Victory overlay missing.")
	var tick: int = world.tick
	game._process(0.25)
	_check(tick == world.tick, "Match did not freeze after victory.")
	_press(menu, "Play Again")
	game = launcher.arena.skirmish
	_check(game.world.tick == 0 and game.world.factions[0].civ_id == "ottomans", "Replay did not preserve setup.")
	game._actor_of_kind("keep", 0).hp = 0
	game._process(0.15)
	_check(menu._shade.visible and _has_label(menu, "Defeat"), "Defeat overlay missing.")
	_press(menu, "Setup")
	_check(menu._shade.visible and launcher.arena.skirmish == null and launcher.settings.map == "twin_castles",
		"Setup did not return to the picker and retain the map.")
	menu._groups.map[0].pressed.emit()
	menu._groups.player[1].pressed.emit()
	_press(menu, "Start Match")
	game = launcher.arena.skirmish
	world = game.world
	var shore: Vector2i = _coast(world)
	var boat = world.spawn("viking_longboat", 0, Vector2(shore))
	var land: Vector2i = shore + Vector2i.LEFT
	var raider = world.spawn("huskarl", 0, Vector2(land))
	game.battle.sync(0.0)
	game._select([boat.id])
	_press(game.hud, "Board")
	game._tap(game.screen_center(raider.id))
	world.step()
	game.hud.refresh()
	_check(raider.carrier == boat.id and not game.hud._unload.disabled, "Board context action failed.")
	_press(game.hud, "Unload")
	for i in 5:
		world.step()
	_check(raider.carrier == 0, "Unload context action failed.")
	for id: String in MAP_IDS.slice(2):
		launcher.show_setup()
		var card: Button = menu._groups.map[MAP_IDS.find(id)]
		_check(card.get_meta("value") == id and card.custom_minimum_size.y >= 56, "Missing map touch target for " + id)
		card.pressed.emit()
		_check(launcher.arena.map_id == id and launcher.arena.preview_only and launcher.arena.skirmish == null,
			"Setup preview opened the wrong scene for " + id)
		_press(menu, "Start Match")
		_check(launcher.arena.map_id == id and launcher.arena.skirmish != null, "Setup did not launch " + id)

	if failures == 0:
		print("Skirmish flow checks passed (setup, bridge, upgrade, context orders, victory, defeat and replay).")
	quit(1 if failures else 0)


func _coast(world) -> Vector2i:
	for x in range(-22, -12):
		for z in range(7, 19):
			var cell := Vector2i(x, z)
			if world.grid.traversable(cell, true) and world.grid.traversable(cell + Vector2i.LEFT):
				return cell
	return Vector2i.ZERO


func _press(parent: Node, title: String) -> void:
	for button in parent.find_children("*", "Button", true, false):
		if button.text == title:
			button.pressed.emit()
			return
	_check(false, "Button missing: " + title)


func _has_label(parent: Node, title: String) -> bool:
	return parent.find_children("*", "Label", true, false).any(func(label: Label) -> bool: return label.text == title)


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
