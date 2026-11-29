extends SceneTree

const TWIN_CASTLES := preload("res://maps/twin_castles.tscn")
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
	_game.set_process(false)
	_game.camera.set_process(false)
	_game.camera.frame(_game._actor_of_kind("keep", 0).position + Vector2(3, 3), 31.0, true)
	_check(_map.models.entries.size() == 53, "The model manifest did not load the full roster.")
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
	var start := target - Vector2(28, 46)
	var end := target + Vector2(82, 38)
	_game.toggle_select()
	_touch(start, true)
	_motion(start, end)
	_check(not _game.camera.select_once, "One-shot Select did not reset.")
	_check(_game.overlay.marquee.has_area(), "Box select did not show the drag marquee.")
	_touch(end, false)
	_check(not _game.overlay.marquee.has_area() and not _game.selected.is_empty()
		and _game.camera.position.is_equal_approx(camera_position),
		"Box drag moved the camera, selected no units, or left the marquee visible.")
	_camera_gestures()
	await _build_gestures()

	_game.select_idle()
	_check(_game.primary_actor().kind == "peasant", "Idle Worker did not select a Peasant.")
	_game._select([])
	_game.open_menu("build")
	_game.arm_placement("wooden_wall_segment")
	start = _project(Vector2(-60, 1))
	end = _project(Vector2(-58, 1))
	var balance: int = _game.world.stock(0).Wood
	var nearest = _game.world.find_builder(0, Vector2(-60, 1))
	_touch(start, true)
	_motion(start, end)
	_check(_game.plan.get("valid", false) and _game.plan.cost.Wood == 9, "Touch drag did not price a valid line.")
	_touch(end, false)
	_check(_game.placement_kind != "" and _game.world.stock(0).Wood == balance,
		"Releasing a valid drag line committed before confirmation.")
	_game.toggle_chain()
	_game.confirm_placement()
	_check(_game.placement_kind != "" and _game.plan.is_empty() and _game.world.stock(0).Wood == balance - 9,
		"Confirm did not build the wall and keep Chain active.")
	_check(nearest.order == "build" and not nearest.build_sites.is_empty(), "Build did not dispatch the nearest worker.")
	_game.back()
	_check(_game.placement_kind.is_empty() and _game.plan.is_empty(), "Cancel did not clear the preview.")
	_game.back()
	_check(_game.world.wall_at(Vector2i(-59, 1)) != null, "Wall line did not occupy its central cell.")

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

	_map.free()
	for scene in [MAP, TWIN_CASTLES]:
		_map = scene.instantiate()
		_map.match_settings = {"player": "ottomans", "opponent": "teutons", "difficulty": 1}
		root.add_child(_map)
		_game = _map.skirmish
		_game.set_process(false)
		_game.camera.set_process(false)
		_target_orders()
		_map.free()
	if _failures == 0:
		print("Match checks passed (touch scrolling, camera gestures, selection, placement, worker dispatch and orders).")
	quit(1 if _failures else 0)


func _check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failures += 1


func _project(at: Vector2) -> Vector2:
	return _game.camera.unproject_position(_map.ground_position(at))


func _touch(at: Vector2, pressed: bool, index := 0) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	root.push_input(event, true)


func _motion(from: Vector2, to: Vector2, index := 0, velocity := Vector2.ZERO) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = to
	event.relative = to - from
	event.velocity = velocity
	root.push_input(event, true)


func _camera_gestures() -> void:
	var camera = _game.camera
	var focused: Vector2 = camera._target
	var span: float = camera._target_span
	var yaw: float = camera._target_yaw
	var first := Vector2(320, 375)
	var second := Vector2(520, 395)
	_touch(first, true)
	camera._pressed_at -= camera.HOLD_MS
	_motion(first, first + Vector2(22, 32))
	_check(_game.overlay.marquee.has_area(), "First finger did not begin selection.")
	first += Vector2(22, 32)
	_touch(second, true, 1)
	_check(not _game.overlay.marquee.has_area(), "Second finger did not cancel selection.")
	_motion(first, first + Vector2(-48, 41))
	_motion(second, second + Vector2(31, -12), 1)
	_touch(first + Vector2(-48, 41), false)
	_touch(second + Vector2(31, -12), false, 1)
	_check(not camera._target.is_equal_approx(focused) and not is_equal_approx(camera._target_span, span)
		and not is_equal_approx(camera._target_yaw, yaw), "Two-finger gesture did not pan, pinch and twist.")
	focused = camera._target
	_touch(first, true)
	_motion(first, first + Vector2(80, 0))
	_touch(first + Vector2(80, 0), false)
	_check(not camera._target.is_equal_approx(focused) and not _game.overlay.marquee.has_area(), "Default one-finger drag did not pan.")
	_mouse_button(first, MOUSE_BUTTON_LEFT, true)
	_mouse_motion(first, first + Vector2(80, 50))
	_check(_game.overlay.marquee.has_area(), "Left mouse drag did not select.")
	_mouse_button(first + Vector2(80, 50), MOUSE_BUTTON_LEFT, false)
	focused = camera._target
	_mouse_button(first, MOUSE_BUTTON_RIGHT, true)
	_mouse_motion(first, first + Vector2(90, 0))
	_mouse_button(first + Vector2(90, 0), MOUSE_BUTTON_RIGHT, false)
	_check(not camera._target.is_equal_approx(focused), "Right mouse drag did not pan.")
	camera.frame(_game._actor_of_kind("keep", 0).position + Vector2(3, 3), 31.0, true)


func _mouse_button(at: Vector2, button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = button
	event.pressed = down
	root.push_input(event, true)


func _build_gestures() -> void:
	var camera = _game.camera
	_game._select([])
	_game.open_menu("build")
	var hud = _game.hud
	hud._set_tab("Military")
	await process_frame
	await process_frame
	var scroller := hud._body.find_child("BuildingCards", true, false) as ScrollContainer
	var range_card := scroller.find_child("shooting_range", true, false) as Button
	var start := range_card.get_global_rect().get_center()
	var camera_center: Vector2 = camera._target
	var camera_span: float = camera._target_span
	_touch(start, true)
	_check(camera._touches.is_empty(), "A touch beginning on a building tile was captured by the camera.")
	_motion(start, start - Vector2(46, 0))
	_motion(start - Vector2(46, 0), start - Vector2(90, 0), 0, Vector2(-600, 0))
	_check(scroller.scroll_horizontal > 0, "Touch dragging across a building card did not scroll.")
	_touch(start - Vector2(90, 0), false)
	var before_coast := scroller.scroll_horizontal
	await create_timer(0.1).timeout
	_check(scroller.scroll_horizontal > before_coast, "The building strip did not coast after a quick swipe.")
	_touch(start, true)
	_motion(start, Vector2(4, start.y - 55))
	_touch(Vector2(4, start.y - 55), false)
	_check(camera._target.is_equal_approx(camera_center) and is_equal_approx(camera._target_span, camera_span)
			and camera._touches.is_empty() and _game.placement_kind.is_empty(),
		"A swipe off the tray moved the camera or activated a building.")
	_touch(start, true)
	_motion(start, start + Vector2(320, 0))
	_touch(start + Vector2(320, 0), false)
	_check(scroller.scroll_horizontal == 0 and _game.placement_kind.is_empty(), "Reverse swipe did not return to the first card.")
	await process_frame
	start = range_card.get_global_rect().get_center()
	_touch(start, true)
	_touch(start, false)
	var cost: Dictionary = preload("res://data/roster.gd").BUILDINGS["shooting_range"].cost
	_check(_game.placement_kind == "shooting_range"
			and hud._detail.text.contains("%d Wood + %d Metal" % [cost.Wood, cost.Metal]),
		"A short tap did not open Shooting Range placement with its cost.")
	_game.back()
	_game.back()


func _mouse_motion(from: Vector2, to: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = to
	event.relative = to - from
	root.push_input(event, true)


func _target_orders() -> void:
	var worker = _game._actor_of_kind("peasant", 0, true)
	for kind in ["oak_tree", "metal_ore", "gold_ore", "wheat_farm"]:
		var source
		for actor in _game.world.actors.values():
			if actor.kind == kind and actor.position.x < 0.0:
				source = actor
				break
		_check(source != null, "Missing harvestable " + kind)
		if not source:
			continue
		_game._select([worker.id])
		_game.camera.frame(source.position, 18.0, true)
		var target := _beside(source)
		_touch(target, true)
		_touch(target, false)
		_check(worker.order == "gather" and worker.source == source.id,
			"Nearby tap did not snap to %s on %s." % [kind, _map.map_name])
	var enemy = _game._actor_of_kind("spearman", 1)
	var scout = _game.world.spawn("spearman", 0, enemy.position + Vector2(-3, 0))
	_game.battle.sync(0.0)
	_game.camera.frame(enemy.position, 18.0, true)
	var at: Vector2 = _game.screen_center(scout.id)
	var start := at - Vector2(17, 17)
	var end := at + Vector2(17, 17)
	_game.toggle_select()
	_touch(start, true)
	_motion(start, end)
	_touch(end, false)
	_check(scout.id in _game.selected, "Direct drag did not select the attacker.")
	var target := _beside(enemy)
	_touch(target, true)
	_touch(target, false)
	_check(scout.order == "attack" and scout.target == enemy.id,
		"Drag selection did not attack a nearby enemy on " + _map.map_name)


func _beside(actor) -> Vector2:
	for angle in 16:
		var offset := Vector2.from_angle(TAU * angle / 16.0) * (1.4 + float(actor.radius()))
		var point := _project(actor.position + offset)
		if _game._pick_actor(point) != null:
			continue
		var ground: Vector2 = _map.pick_ground(point)
		var distance: float = actor.position.distance_to(ground)
		var clear := true
		for other in _game.world.actors.values():
			var competing: bool = other.faction == 1 if actor.faction == 1 else not other.resource.is_empty() and other.faction != 1
			if other != actor and competing and other.position.distance_to(ground) - other.radius() < distance - actor.radius():
				clear = false
				break
		if clear:
			return point
	_check(false, "Could not find a nearby miss for " + actor.kind)
	return _game.screen_center(actor.id)
