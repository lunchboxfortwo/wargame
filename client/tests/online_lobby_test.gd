extends SceneTree

const Directory := preload("res://net/lobby_directory.gd")
const Session := preload("res://net/online_session.gd")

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
	var created := await Directory.create_room(root, base, {
		"hostName": "Harbor", "mapId": "archipelago_river", "gameSpeed": "fast", "botCount": 1,
	})
	if not _check(created.has("room") and created.has("playerToken"), "Could not create a room."):
		return
	var code: String = created.room.code
	var listed := await Directory.list_rooms(root, base)
	var found := await Directory.list_rooms(root, base, code.to_lower())
	if not _check(found.get("rooms", []).size() == 1 and found.rooms[0].joinable
			and listed.get("rooms", []).any(func(room): return room.code == code), "Open room missing from the directory."):
		return
	_host = _make_session()
	_guest = _make_session()
	_host.join(base, created.room.roomId, "Harbor", created.playerToken)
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
	_host.start_match()
	if not await _until(func(): return _in_sync() and _host.entities.size() == 6, "Both clients received the battlefield."):
		return

	var scout := _unit(_host.player_id, "scout")
	var builder := _unit(_host.player_id, "villager")
	var enemy := _unit(_guest.player_id, "scout")
	# A zero lead guarantees one late admission and exercises same-sequence retry.
	_host._lead = 0
	_host.command({"kind": "Move", "unitIds": [scout], "x": 46, "z": 12})
	_host.command({"kind": "Build", "builderId": builder, "building": "house", "x": 19, "z": 16})
	_guest.command({"kind": "Move", "unitIds": [enemy], "x": 48, "z": 12})
	if not await _until(func(): return (_in_sync() and _host.entities[scout].x > 16
			and not _unit(_host.player_id, "house").is_empty() and _guest.entities[enemy].x < 80), "Move and Build synchronized."):
		return
	_host.command({"kind": "Attack", "unitIds": [scout], "targetId": enemy})
	if not await _until(func(): return _in_sync() and _guest.entities[enemy].hp < 200, "Attack damage synchronized.", 12.0):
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
	_host.command({"kind": "Build", "builderId": builder, "building": "farm", "x": 19, "z": 17})
	if not await _until(func(): return (saw_snapshot[0] and _in_sync() and _guest.tick > last_tick
			and not _unit(_host.player_id, "farm").is_empty()), "Reconnect replaced stale state and resumed live deltas."):
		return
	if not _check(_guest.player_token == token and _guest.player_id == seat and _guest.next_sequence == 2,
			"Reconnect preserved the same seat and sequence."):
		return
	_guest.command({"kind": "Move", "unitIds": [enemy], "x": 51, "z": 12})
	if not await _until(func(): return _in_sync() and _guest.next_sequence == 3 and _guest.entities[enemy].x >= 50,
			"The reconnected client could issue orders."):
		return
	if not _check(_errors.is_empty(), "Unexpected server errors: " + ", ".join(_errors)):
		return
	_guest.leave()
	_host.leave()
	await create_timer(0.6).timeout
	print("Online checks passed (two live Godot clients, room directory, lobby settings, commands, reconnect).")
	quit()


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
