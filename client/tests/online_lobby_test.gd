extends SceneTree

const Launcher := preload("res://game/launcher.tscn")
const Directory := preload("res://net/lobby_directory.gd")
const Session := preload("res://net/online_session.gd")
const MAP_CHOICES := ["Archipelago River", "Twin Castles", "Frostfjord Crossing", "Three Beacons", "Citadel of the Sun"]
const ALTERNATE_MAPS := ["twin_castles", "frostfjord_crossing", "three_beacons", "citadel_of_the_sun"]

var _launcher: Node3D
var _host: Session
var _guest: Session
var _errors: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		_fail("Pass the live Node.js lobby server URL after --.")
		return
	var base := args[0]
	var health := await Directory.health(root, base)
	if not _check(health.get("tickRate") == 10, "The live lobby server did not report its tick rate."):
		return
	if not await _create_host(base):
		return
	var code: String = _host.room.code
	var listed := await Directory.list_rooms(root, base)
	var found := await Directory.list_rooms(root, base, code.to_lower())
	if not _check(found.get("rooms", []).size() == 1 and found.rooms[0].joinable
			and listed.get("rooms", []).any(func(room): return room.code == code), "Open room missing from the directory."):
		return
	_guest = _make_session()
	_guest.join(base, code, "Sable")
	if not await _until(func(): return _same_room() and _host.room.players.size() == 3, "Both clients joined."):
		return
	_host.remove_bot(_host.room.players.filter(func(seat): return seat.bot)[0].id)
	if not await _until(func(): return _same_room() and _host.room.players.size() == 2, "Host removed the bot."):
		return
	_host.add_bot()
	if not await _until(func(): return _same_room() and _host.room.players.size() == 3, "Host added the bot."):
		return
	_host.remove_bot(_host.room.players.filter(func(seat): return seat.bot)[0].id)
	if not await _until(func(): return _same_room() and _host.room.players.size() == 2, "Bot seat was released."):
		return
	_host.change_player("teutons", 3, "#1565C0")
	_guest.change_player("japanese", 4, "#F9A825")
	if not await _until(func(): return (_same_room() and _seat_matches(_host, "teutons", 3, "#1565C0")
			and _seat_matches(_guest, "japanese", 4, "#F9A825")), "Civilization, team and color synced."):
		return
	_host.set_player_ready(true)
	_guest.set_player_ready(true)
	if not await _until(func(): return _same_room() and _host.player().ready and _guest.player().ready, "Ready flags synced."):
		return
	_button(_launcher.online, "Start Match").pressed.emit()
	if not await _until(func():
		return is_instance_valid(_launcher.online_match) and _in_sync() and _host.entities.size() == 6,
		"Both clients received the battlefield and the launcher opened the arena."):
		return

	if not _check(_host.bounds == Vector2(201, 131) and _guest.bounds == _host.bounds, "Both clients received the expanded server bounds."):
		return
	var scout := _unit(_host.player_id, "scout")
	var builder := _unit(_host.player_id, "villager")
	var enemy := _unit(_guest.player_id, "scout")
	# A zero lead guarantees one late admission and exercises same-sequence retry.
	_host._lead = 0
	_host.command({"kind": "Move", "unitIds": [scout], "x": 98, "z": 55})
	if not _place_building(builder, "Build House", Vector2(48, 60), true):
		return
	_guest.command({"kind": "Move", "unitIds": [enemy], "x": 102, "z": 55})
	if not await _until(func(): return (_in_sync() and _host.entities[scout].x > 46
			and not _unit(_host.player_id, "house").is_empty() and _guest.entities[enemy].x < 154), "Move and a house placed by touch synchronized."):
		return
	_host.command({"kind": "Attack", "unitIds": [scout], "targetId": enemy})
	if not await _until(func(): return _in_sync() and _guest.entities[enemy].hp < 200, "Attack damage synchronized.", 20.0):
		return
	if not _check(_host.next_sequence == 4 and _host.last_accepted_tick > 0 and _host._lead > 0, "Late order retried with the original sequence and a new target tick."):
		return

	var token := _guest.player_token
	var seat := _guest.player_id
	var last_tick := _guest.tick
	_guest.entities["stale"] = {}
	var saw_snapshot := [false]
	_guest.snapshot_received.connect(func(): saw_snapshot[0] = true, CONNECT_ONE_SHOT)
	_guest._peer.close(1011, "Test transport loss")
	if not await _until(func(): return _guest.status == "reconnecting", "Lost transport triggered automatic reconnect."):
		return
	if not _place_building(builder, "Build Farm", Vector2(51, 60), false):
		return
	if not await _until(func(): return (saw_snapshot[0] and _in_sync() and _guest.tick > last_tick
			and not _unit(_host.player_id, "farm").is_empty()), "Reconnect received the farm placed by mouse and resumed live deltas."):
		return
	if not _check(_guest.player_token == token and _guest.player_id == seat and _guest.next_sequence == 2,
			"Reconnect preserved the same seat and sequence."):
		return
	_guest.command({"kind": "Move", "unitIds": [enemy], "x": 105, "z": 55})
	if not await _until(func(): return _in_sync() and _guest.next_sequence == 3 and _guest.entities[enemy].x >= 104,
			"The reconnected client could issue orders."):
		return
	if not await _check_edge_orders(scout):
		return
	if not await _check_remote_construction():
		return
	if not await _leave_match():
		return
	_guest.leave()
	await create_timer(0.6).timeout
	_guest = null
	for index in ALTERNATE_MAPS.size():
		if not await _check_map_launch(base, index + 1, ALTERNATE_MAPS[index]):
			return
	if not _check(_errors.is_empty(), "Unexpected server errors: " + ", ".join(_errors)):
		return
	print("Online checks passed (lobby creation, live touch and mouse placement, synchronized commands, reconnect and match exit).")
	quit()


func _check_remote_construction() -> bool:
	var arena = _launcher.online_match
	for entry in [["shipyard", Vector2i(-47, 33)], ["storage", Vector2i(-49, -47)], ["house", Vector2i(-45, -47)]]:
		arena.placement_kind = entry[0]
		arena._preview_start = entry[1]
		arena._preview_end = entry[1]
		arena._update_plan()
		if not _check(arena.plan.valid, "Online preview refused %s at %s." % entry):
			return false
		if not _check(arena._commit_placement(), "Online command refused %s." % entry[0]):
			return false
		var expected: Vector2 = arena._server_point(Vector2(entry[1]))
		if not await _until(func(): return _in_sync() and _host.entities.values().any(
				func(entity): return entity.kind == entry[0] and Vector2(entity.x, entity.z) == expected), "Remote Online construction"):
			return false
		arena.back()
	return true


func _check_edge_orders(scout: String) -> bool:
	var match_view = _launcher.online_match
	var outside: Vector2 = match_view._world_point(_host.bounds + Vector2(3, 3))
	match_view.camera.frame(outside, 36.0, true)
	var screen: Vector2 = match_view.camera.unproject_position(Vector3(outside.x, 0.15, outside.y))
	var picked: Vector2 = match_view._server_point(_launcher.arena.pick_ground(screen))
	if not _check(picked.x >= _host.bounds.x and picked.y >= _host.bounds.y, "Edge tap landed past both map limits."):
		return false
	match_view._select([int(scout)])
	var sequence := _host.next_sequence
	match_view._tap(screen)
	if not await _until(func(): return _host.next_sequence == sequence + 1, "Server accepted the edge-tapped Move order."):
		return false
	match_view.placement_kind = "house"
	match_view._preview_end = Vector2i(outside)
	match_view._update_plan()
	var tile: Dictionary = match_view.plan.tiles[0]
	var cell: Vector2 = match_view._server_point(Vector2(tile.cell))
	var valid_preview: bool = cell == _host.bounds - Vector2.ONE and not tile.valid and tile.reason == "Unsuitable ground"
	match_view.back()
	return _check(valid_preview, "Edge build preview used the last legal cell and rejected its out-of-bounds footprint.")


func _create_host(base: String) -> bool:
	_launcher = Launcher.instantiate()
	root.add_child(_launcher)
	_launcher.show_online()
	var lobbies = _launcher.online
	lobbies._nickname.text = "Harbor"
	lobbies._server.text = base
	lobbies._connect_server()
	_button(lobbies, "Create Lobby").pressed.emit()
	var options: Array[Node] = lobbies._body.find_children("*", "OptionButton", true, false)
	var map_picker: OptionButton = options[0]
	var captions: Array = []
	for index in map_picker.item_count:
		captions.append(map_picker.get_item_text(index))
	if not _check(captions == MAP_CHOICES, "The Create Room map picker is missing maps."):
		return false
	options[1].select(1)
	options[2].select(1)
	var create := _button(lobbies, "Create Open Room")
	create.pressed.emit()
	if not await _until(func(): return lobbies.session != null and lobbies.session.status == "connecting",
			"Room created and WebSocket join still in flight."):
		return false
	if not _check(create.disabled, "Room creation stayed disabled while the host joined over WebSocket."):
		return false
	_host = lobbies.session
	_host.failed.connect(func(code): _errors.append(code))
	return await _until(func(): return lobbies._page == "ready", "Host joined the ready room.")


func _check_map_launch(base: String, index: int, id: String) -> bool:
	var lobbies = _launcher.online
	_button(lobbies, "Create Lobby").pressed.emit()
	var picker: OptionButton = lobbies._body.find_children("*", "OptionButton", true, false)[0]
	picker.select(index)
	_button(lobbies, "Create Open Room").pressed.emit()
	if not await _until(func(): return lobbies._page == "ready", "Host created " + id):
		return false
	_host = lobbies.session
	_guest = _make_session()
	_guest.join(base, _host.room.code, "Sable")
	if not await _until(func(): return _same_room() and _host.room.players.size() == 2, "Guest joined " + id):
		return false
	_host.set_player_ready(true)
	_guest.set_player_ready(true)
	if not await _until(func(): return _same_room() and _host.player().ready and _guest.player().ready, "Both ready on " + id):
		return false
	_button(lobbies, "Start Match").pressed.emit()
	if not await _until(func(): return is_instance_valid(_launcher.online_match) and _in_sync(), "Started " + id):
		return false
	if not _check(_launcher.arena.map_id == id and _guest.room.mapId == id, "Lobby opened the wrong scene for " + id):
		return false
	for actor in _launcher.online_match.world.actors.values():
		var cell := Vector2i(actor.position.round())
		if not _check(_launcher.arena.walkable(cell, false, false), "Online seat spawned off land on " + id):
			return false
	if not await _leave_match():
		return false
	_guest.leave()
	_guest = null
	return true


func _place_building(builder: String, caption: String, tile: Vector2, touch: bool) -> bool:
	var arena = _launcher.online_match
	arena._select([])
	_button(arena, "Build").pressed.emit()
	var tile_name := "house" if caption.ends_with("House") else "wheat_farm"
	var button: Button = arena.hud._body.find_child(tile_name, true, false)
	if not _check(button != null and button.is_visible_in_tree(), "Build rail exposed " + caption + " without a selected worker."):
		return false
	button.pressed.emit()
	var point: Vector2 = arena._world_point(tile)
	var home = arena.world.actors[int(builder)].position
	arena.camera.frame(home, 30, true)
	_tap(arena.camera.unproject_position(arena.map.ground_position(point)), touch)
	if not _check(arena.plan.get("valid", false), "A valid " + caption + " blueprint appeared: " + str(arena.plan)):
		return false
	_button(arena, "✓").pressed.emit()
	return _check(arena.selected.is_empty() and arena.placement_kind.is_empty(), caption + " confirmed without a selected worker.")


func _tap(at: Vector2, touch: bool) -> void:
	for pressed: bool in [true, false]:
		if touch:
			var event := InputEventScreenTouch.new()
			event.position = at
			event.pressed = pressed
			root.push_input(event, true)
		else:
			var event := InputEventMouseButton.new()
			event.position = at
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = pressed
			root.push_input(event, true)


func _leave_match() -> bool:
	var arena = _launcher.online_match
	var seat := _host.player_id
	_button(arena, "Leave").pressed.emit()
	if not _check(_launcher.online_match == null and not arena.is_inside_tree()
			and _launcher.online._page == "browser" and _host.status == "leaving",
			"Leaving detached the match, showed the browser, and began closing the session."):
		return false
	# Deliver the close notification before the detached arena is freed.
	_host.connection_changed.emit()
	if not _check(not _host.connection_changed.is_connected(arena._connection)
			and not _host.delta_received.is_connected(arena._delta), "The detached match stopped receiving session updates."):
		return false
	return await _until(func():
		return not is_instance_valid(_host) and _guest.room.players.any(func(player):
			return player.id == seat and player.connection == "departed"), "The server released the departing host.")


func _button(parent: Node, caption: String) -> Button:
	for button: Button in parent.find_children("*", "Button", true, false):
		if button.text == caption or button.name == caption:
			return button
	return null


func _make_session() -> Session:
	var client := Session.new()
	client.failed.connect(func(code): _errors.append(code))
	root.add_child(client)
	return client


func _same_room() -> bool:
	return _host.status == "connected" and _guest.status == "connected" and _host.room == _guest.room


func _seat_matches(client: Session, civ: String, team: int, color: String) -> bool:
	var player := client.player()
	return player.civ == civ and player.team == team and player.color == color


func _in_sync() -> bool:
	return _same_room() and _host.tick >= 0 and _host.tick == _guest.tick and _host.entities == _guest.entities


func _unit(owner: String, kind: String) -> String:
	for entity: Dictionary in _host.entities.values():
		if entity.ownerId == owner and entity.kind == kind:
			return entity.id
	return ""


func _until(predicate: Callable, expectation: String, seconds := 6.0) -> bool:
	var deadline := Time.get_ticks_msec() + roundi(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		await process_frame
	_fail("Timed out: " + expectation + " Errors: " + ", ".join(_errors))
	return false


func _check(condition: bool, expectation: String) -> bool:
	if not condition:
		_fail(expectation)
	return condition


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
