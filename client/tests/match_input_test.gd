extends SceneTree

const MAP := preload("res://maps/archipelago_river.tscn")

var _map
var _game
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_map = MAP.instantiate()
	root.add_child(_map)
	_game = _map.skirmish
	await process_frame
	_check(_map.models.entries.size() == 49, "The model manifest did not load the full roster.")
	for key in _map.models.entries:
		var model = _map.models.make(key)
		_check(model != null, "Model could not be instantiated: " + key)
		if model:
			model.free()

	var spear = _game._actor_of_kind("spearman", 0)
	var target: Vector2 = _game.screen_center(spear.id)
	_touch(target, true)
	_touch(target, false)
	_check(_game.selected == [spear.id], "Single touch did not select its matching unit.")
	_touch(target, true)
	_touch(target, false)
	_check(_game.selected.size() == 2 and _game.selection_is_same_kind(), "Double touch did not select the visible unit type.")

	var camera_position: Vector3 = _game.camera.position
	_game.toggle_box()
	var start := target - Vector2(28, 46)
	var end := target + Vector2(82, 38)
	_touch(start, true)
	_motion(start, end)
	_check(_game.overlay.marquee.has_area(), "Box select did not show the drag marquee.")
	_touch(end, false)
	_check(not _game.box_mode and not _game.selected.is_empty() and _game.camera.position.is_equal_approx(camera_position),
		"Box drag moved the camera, selected no units, or stayed armed.")

	_game.select_idle()
	_check(_game.primary_actor().kind == "peasant", "Idle Worker did not select a Peasant.")
	_game.open_menu("walls")
	_game.arm_placement("wooden_wall_segment")
	start = _project(Vector2(-37, 4))
	end = _project(Vector2(-35, 4))
	var balance: int = _game.world.stock(0).Wood
	_touch(start, true)
	_motion(start, end)
	_check(_game.plan.get("valid", false) and _game.plan.cost.Wood == 9, "Touch drag did not price a valid line.")
	_touch(end, false)
	_check(_game.placement_kind == "" and _game.world.stock(0).Wood == balance - 9,
		"Releasing a valid drag line did not build the wall.")
	_check(_game.world.wall_at(Vector2i(-36, 4)) != null, "Wall line did not occupy its central cell.")

	var scout = _game.world.spawn("light_cavalry", 0, Vector2(-21, 0))
	var cross: PackedVector2Array = _game.world.grid.path(scout, Vector2(16, 2), 0.0)
	_check(not cross.is_empty(), "The map's ford did not connect the two islands for a normal unit.")
	var barracks = _game._actor_of_kind("barracks", 0)
	target = _game.screen_center(barracks.id)
	_touch(target, true)
	_touch(target, false)
	_check(_game.primary_actor() == barracks, "Touch did not select the barracks.")
	_game.train("spearman")
	_check(barracks.queue.size() == 1 and _game.hud._ring.visible, "Training queue and progress ring did not update together.")

	if _failures == 0:
		print("Match checks passed (models, tap, double-tap, box drag, wall placement, crossing, training HUD).")
	quit(1 if _failures else 0)


func _check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failures += 1


func _project(at: Vector2) -> Vector2:
	return _game.camera.unproject_position(_map.ground_position(at))


func _touch(at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = at
	event.pressed = pressed
	root.push_input(event, true)


func _motion(from: Vector2, to: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.position = to
	event.relative = to - from
	root.push_input(event, true)
