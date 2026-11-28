extends SceneTree

const MAP := preload("res://maps/archipelago_river.tscn")
const Combat := preload("res://sim/attack_control.gd")

var _output := ""
var _map
var _game


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or RenderingServer.get_current_rendering_method() != "mobile":
		push_error("Use the Linux Mobile renderer and pass the screenshot directory after --.")
		quit(1)
		return
	_output = args[0]
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		push_error("Could not create " + _output)
		quit(1)
		return

	_map = MAP.instantiate()
	root.add_child(_map)
	_game = _map.skirmish
	await _frames(10)
	_select_visible(["peasant"], 4)
	await _frames(4)
	if not await _save("chunk3-base-hud.png"):
		return

	_game.open_menu("walls")
	_game.arm_placement("wooden_wall_segment")
	var start := _screen(Vector2(-40, 4))
	var end := _screen(Vector2(-22, 8))
	_game.camera.drag_started.emit(start)
	_game.camera.drag_updated.emit(end)
	await _frames(5)
	var valid := 0
	for tile in _game.plan.tiles:
		valid += int(tile.valid)
	if valid == 0 or valid == _game.plan.tiles.size():
		push_error("Wall proof needs both valid and blocked tiles.")
		quit(1)
		return
	if not await _save("chunk3-wall-preview.png"):
		return
	_game.back()

	# Stage an encounter at the enemy wall, then let the regular battle run.
	_game.camera.frame(Vector2(19, 3), 19.0, true)
	var siege = _game.world.spawn("catapult", 0, Vector2(12, 0), Vector2.RIGHT)
	var ram = _game.world.spawn("battering_ram", 0, Vector2(18, 1), Vector2.DOWN)
	var red = _game.world.spawn("spearman", 0, Vector2(21, 0), Vector2.RIGHT)
	var archer = _game.world.spawn("archer", 0, Vector2(14, 1), Vector2.RIGHT)
	var siege_two = _game.world.spawn("catapult", 0, Vector2(15, 4), Vector2.RIGHT)
	siege_two.order = "stop"
	var blue = _game.world.spawn("swordsman", 1, Vector2(23, 0), Vector2.LEFT)
	var tower = _game.world.wall_at(Vector2i(18, 3))
	tower.hp = 600
	blue.hp = 190
	Combat.apply_effect(blue, "Burning", 50)
	_game._select([siege.id, ram.id, red.id, archer.id])
	_game.world.order_units(0, [siege.id, ram.id], "attack", tower.position, tower.id)
	_game.world.order_units(0, [red.id, archer.id], "attack", blue.position, blue.id)
	await _frames(18)
	_game.world.order_units(0, [siege_two.id], "attack", tower.position, tower.id)
	await _frames(8)
	if not await _save("chunk3-combat-vfx.png"):
		return
	quit()


func _select_visible(kinds: Array[String], limit: int) -> void:
	var ids := []
	for id in _game.views:
		var actor = _game.world.actors[id]
		if actor.faction == 0 and actor.kind in kinds:
			ids.append(id)
			if ids.size() == limit:
				break
	_game._select(ids)


func _screen(at: Vector2) -> Vector2:
	return _game.camera.unproject_position(_map.ground_position(at))


func _frames(count: int) -> void:
	for _frame in count:
		await process_frame


func _save(name: String) -> bool:
	await RenderingServer.frame_post_draw
	var target := _output.path_join(name)
	var frame := root.get_texture().get_image()
	if frame.save_png(target) != OK:
		push_error("Could not save " + target)
		quit(1)
		return false
	print("Saved ", target)
	return true
