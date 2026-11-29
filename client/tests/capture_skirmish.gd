extends SceneTree

const Launcher := preload("res://game/launcher.tscn")
const Actor := preload("res://sim/actor.gd")
const Grid := preload("res://sim/grid.gd")

var _launcher
var _output: String
var _game
var _world


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or RenderingServer.get_current_rendering_method() != "mobile":
		push_error("Use Godot's Mobile renderer and pass the screenshot directory after --.")
		quit(1)
		return
	_output = args[0]
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		push_error("Could not create " + _output)
		quit(1)
		return
	_launcher = Launcher.instantiate()
	root.add_child(_launcher)
	await _frames(6)
	_launcher.menu._pick("player")
	await _frames(2)
	if not await _save("chunk4-civ-picker.png"):
		return

	await _siege()
	if not await _save("chunk4-ottoman-vs-teuton.png"):
		return

	await _raid()
	if await _save("chunk4-viking-vs-japanese.png"):
		quit()


func _stage(player: String, opponent: String, map: String) -> void:
	_launcher.settings = {"player": player, "opponent": opponent, "map": map, "difficulty": 1}
	_launcher.start_match()
	_game = _launcher.arena.skirmish
	_game.set_process(false)
	_world = _game.world
	_world.controllers.clear()
	_game._select([])
	for actor: Actor in _world.actors.values():
		if actor.kind != "keep" and actor.faction >= 0:
			_world._remove(actor)
	_world.spawn("house", 0, Vector2(-41, -5))
	_world.spawn("house", 1, Vector2(41, 5))
	for _tier in 2:
		for faction in 2:
			for resource in ["Food", "Wood", "Metal", "Gold"]:
				_world.stock(faction)[resource] = 500
			_world.upgrade(faction)
		_ticks(350)
	_game._select([])


func _siege() -> void:
	_stage("ottomans", "teutons", "twin_castles")
	_game.camera.frame(Vector2(27.7, 1.6), 21.5, true)
	var gate: Actor = _world.spawn("stone_wall_gate", 1, Vector2(28, 4), Vector2.RIGHT)
	gate.hp = 140
	for z in [-3, -2, -1, 0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 11]:
		var kind := "stone_wall_tower" if z in [-1, 9] else "stone_wall_segment"
		_world.spawn(kind, 1, Vector2(28, z), Vector2.RIGHT)
	var bombards: Array = []
	for at in [Vector2(20, 1), Vector2(21, 4), Vector2(20, 8)]:
		var cell := _nearest_cell(Vector2i(at), false)
		var gun: Actor = _world.spawn("great_turkish_bombard", 0, Vector2(cell), Vector2.RIGHT)
		bombards.append(gun.id)
		_world.toggle_deploy(0, [gun.id])
	for at in [Vector2(24, 1), Vector2(24, 3), Vector2(24, 7), Vector2(23, 9)]:
		_world.spawn("janissary", 0, Vector2(_nearest_cell(Vector2i(at), false)), Vector2.RIGHT)
	for at in [Vector2(30, 0), Vector2(32, 0), Vector2(30, 5), Vector2(32, 8)]:
		var knight: Actor = _world.spawn("teutonic_knight", 1, at, Vector2.LEFT)
		knight.order = "hold"
	_world.order_units(0, bombards, "attack", gate.position, gate.id)
	_game._select([bombards[0]])
	_ticks(20)
	await _frames(3)
	_ticks(6)
	assert(not _world.actors.has(gate.id), "The bombard volley did not breach the gate.")
	await _frames(4)


func _raid() -> void:
	_stage("vikings", "japanese", "archipelago_river")
	var shore := Vector2i(27, 12)
	for cell in Grid.footprint(shore, 10):
		if _world.grid.traversable(cell, true) and _world.grid.traversable(cell + Vector2i.UP):
			if Vector2(cell).distance_squared_to(Vector2(26, 15)) < Vector2(shore).distance_squared_to(Vector2(26, 15)) 					or not _world.grid.traversable(shore, true):
				shore = cell
	var front := Vector2(shore)
	_game.camera.frame(front + Vector2(4.0, -3.4), 25.2, true)
	var boats := []
	for offset in [Vector2i(-7, 4), Vector2i(-1, 2), Vector2i(3, 5)]:
		var at := _nearest_cell(shore + offset, true)
		var boat: Actor = _world.spawn("viking_longboat", 0, Vector2(at), Vector2(0.55, -0.84))
		boats.append(boat.id)
	var raiders := []
	for offset in [Vector2i(-3, -2), Vector2i(-1, -2), Vector2i(1, -1), Vector2i(3, -2)]:
		var at := _nearest_cell(shore + offset, false)
		var huskarl: Actor = _world.spawn("huskarl", 0, Vector2(at), Vector2.UP)
		raiders.append(huskarl)
	for offset in [Vector2i(-2, -4), Vector2i(0, -4), Vector2i(2, -3), Vector2i(4, -4)]:
		var at := _nearest_cell(shore + offset, false)
		var samurai: Actor = _world.spawn("samurai", 1, Vector2(at), Vector2.DOWN)
		var target: Actor = raiders.pop_front()
		_world.order_units(1, [samurai.id], "attack", target.position, target.id)
		_world.order_units(0, [target.id], "attack", samurai.position, samurai.id)
	for offset in [Vector2i(-3, -6), Vector2i(0, -7), Vector2i(3, -7), Vector2i(5, -6)]:
		var at := _nearest_cell(shore + offset, false)
		_world.spawn("yumi_archer", 1, Vector2(at), Vector2.DOWN)
	for id in boats:
		var ship: Actor = _world.actors[id]
		var goal := _nearest_cell(ship.cell + Vector2i(5, 1), true)
		_world.order_units(0, [id], "move", Vector2(goal))
	_game._select([boats[1]])
	_ticks(5)
	assert(_world.projectiles.any(func(shot: Dictionary) -> bool: return shot.kind == "viking_longboat"),
		"The longboats did not fire while moving.")
	await _frames(3)


func _nearest_cell(point: Vector2i, naval: bool) -> Vector2i:
	var best := Vector2i.MAX
	var distance := INF
	for cell in Grid.footprint(point, 8):
		if _world.grid.traversable(cell, naval) and not _world.grid.occupied.has(cell) and not _world._unit_at(cell):
			var candidate := Vector2(cell).distance_squared_to(Vector2(point))
			if candidate < distance:
				distance = candidate
				best = cell
	assert(best != Vector2i.MAX, "No suitable cell to stage the encounter.")
	return best


func _ticks(count: int) -> void:
	for i in count:
		_world.step()
		_game.battle.sync(0.1)
	_game.hud.refresh()


func _frames(count: int) -> void:
	for _frame in count:
		await process_frame


func _save(name: String) -> bool:
	await RenderingServer.frame_post_draw
	var target := _output.path_join(name)
	if root.get_texture().get_image().save_png(target) != OK:
		push_error("Could not save " + target)
		quit(1)
		return false
	print("Saved ", target)
	return true
