extends SceneTree

const Launcher := preload("res://game/launcher.tscn")
const Directory := preload("res://net/lobby_directory.gd")
const Session := preload("res://net/online_session.gd")

var _output: String


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or RenderingServer.get_current_rendering_method() != "mobile":
		_fail("Use the Mobile renderer and pass the local server URL and screenshot directory after --.")
		return
	var base := args[0]
	_output = args[1]
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		_fail("Could not create screenshot directory.")
		return
	var launcher = Launcher.instantiate()
	root.add_child(launcher)
	for frame in 4:
		await RenderingServer.frame_post_draw
	var advertised: Array[Session] = []
	for entry in [["Sable", "twin_castles", "fast", 1], ["Ashen Ford", "archipelago_river", "normal", 0]]:
		var created := await Directory.create_room(root, base, {
			"hostName": entry[0], "mapId": entry[1], "gameSpeed": entry[2], "botCount": entry[3],
		})
		if created.has("error"):
			_fail("Could not seed an open room: " + created.error)
			return
		var client := Session.new()
		root.add_child(client)
		client.join(base, created.room.roomId, entry[0], created.playerToken)
		advertised.append(client)
	launcher.show_online()
	var lobbies = launcher.online
	lobbies._nickname.text = "Harbor"
	lobbies._server.text = base
	lobbies._connect_server()
	if not await _until(func(): return lobbies._listed.size() >= 2, "open rooms: " + lobbies._base):
		return
	if not await _save("chunk5-online-lobby.png"):
		return

	lobbies._show_create()
	if not await _save("create-room.png"):
		return
	lobbies._create_room("archipelago_river", "normal", 1)
	if not await _until(func(): return lobbies._page == "ready", "ready room"):
		return
	var host: Session = lobbies.session
	var guest := Session.new()
	root.add_child(guest)
	guest.join(base, host.room.code, "Rowan")
	if not await _until(func(): return host.room.players.size() == 3 and guest.status == "connected", "guest joined"):
		return
	host.change_player("teutons", 1, host.player().color)
	guest.change_player("japanese", 2, guest.player().color)
	if not await _until(func(): return host.player().civ == "teutons" and guest.player().civ == "japanese", "civilizations chosen"):
		return
	host.set_player_ready(true)
	guest.set_player_ready(true)
	if not await _until(func(): return host.room.players.all(func(seat): return seat.ready), "ready flags"):
		return
	if not await _save("chunk5-ready-room.png"):
		return

	host.start_match()
	if not await _until(func():
		return is_instance_valid(launcher.online_match) and host.tick >= 1 and guest.tick >= 1, "match started"):
		print("Host %s at tick %d, guest %s at tick %d" % [host.status, host.tick, guest.status, guest.tick])
		return
	var match_view = launcher.online_match
	var villager: Dictionary = host.entities.values().filter(func(entity):
		return entity.ownerId == host.player_id and entity.kind == "villager")[0]
	var scout: Dictionary = host.entities.values().filter(func(entity):
		return entity.ownerId == host.player_id and entity.kind == "scout")[0]
	match_view.camera.frame(match_view.world.actors[int(villager.id)].position, 24, true)
	match_view.toggle_select()
	var center: Vector2 = match_view.screen_center(int(villager.id))
	var other: Vector2 = match_view.screen_center(int(scout.id))
	var from := center.min(other) - Vector2(12, 12)
	var to := center.max(other) + Vector2(12, 12)
	var touch := InputEventScreenTouch.new()
	touch.position = from
	touch.pressed = true
	root.push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	drag.position = to
	drag.relative = to - from
	root.push_input(drag, true)
	touch = InputEventScreenTouch.new()
	touch.position = to
	root.push_input(touch, true)
	if match_view.selected.size() != 2:
		_fail("The live arena did not select both units through a single-finger drag.")
		return
	match_view.open_menu("build")
	match_view.arm_placement("house")
	var build_point: Vector2 = match_view._world_point(Vector2(48, 60))
	match_view.camera.frame(build_point, 32, true)
	var screen: Vector2 = match_view.camera.unproject_position(match_view.map.ground_position(build_point))
	for pressed: bool in [true, false]:
		touch = InputEventScreenTouch.new()
		touch.position = screen
		touch.pressed = pressed
		root.push_input(touch, true)
	match_view.confirm_placement()
	if not await _until(func(): return host.entities.values().any(func(entity): return entity.kind == "house"), "house built"):
		return
	if not await _save("chunk5-online-match.png"):
		return
	for client in advertised:
		client.leave()
	guest.leave()
	match_view.leave_requested.emit()
	await create_timer(0.6).timeout
	quit()


func _until(condition: Callable, condition_name: String) -> bool:
	var deadline := Time.get_ticks_msec() + 45000
	while not condition.call():
		if Time.get_ticks_msec() >= deadline:
			break
		await process_frame
	if condition.call():
		return true
	_fail("Live capture timed out waiting for " + condition_name + ".")
	return false


func _save(name: String) -> bool:
	for frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := _output.path_join(name)
	if root.get_texture().get_image().save_png(path) != OK:
		_fail("Could not save " + path)
		return false
	print("Saved ", path)
	return true


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
