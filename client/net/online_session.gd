extends Node

signal connection_changed
signal room_changed
signal snapshot_received
signal delta_received(delta: Dictionary)
signal failed(code: String)

const COLORS := ["#C62828", "#1565C0", "#2E7D32", "#F9A825"]

var status := "idle"
var room := {}
var entities := {}
var seats := {}
var player_id := ""
var player_token := ""
var tick := -1
var bounds := Vector2.ZERO
var next_sequence := 1
var last_accepted_tick := 0
var pending_commands: Array = []

var _peer: WebSocketPeer
var _url := ""
var _nickname := ""
var _joining := false
var _deadline := 0
var _retry_at := 0
var _reconnect_until := 0
var _leaving := false
var _queue: Array[Dictionary] = []
var _in_flight := 0
var _command_deadline := 0
var _tick_hint := 0
var _minimum_target := 0
var _lead := 3
var _last_delta_at := 0


func join(base: String, room_key: String, nickname: String, token := "") -> void:
	if not status in ["idle", "failed"]:
		return
	room = {}
	entities = {}
	seats = {}
	player_id = ""
	player_token = token
	tick = -1
	bounds = Vector2.ZERO
	pending_commands = []
	_queue.clear()
	_in_flight = 0
	_reconnect_until = 0
	_leaving = false
	_url = ("wss://" if base.begins_with("https://") else "ws://") + base.get_slice("://", 1) + "/ws/" + room_key.uri_encode()
	_nickname = nickname
	_set_status("connecting")
	_open()


func reconnect() -> void:
	if player_token.is_empty() or _leaving:
		return
	_peer = null
	_reconnect_until = Time.get_ticks_msec() + 60_000
	_retry_at = 0
	_set_status("reconnecting")


func leave() -> void:
	if status == "connected" and _send({"type": "C2S_LEAVE"}):
		_leaving = true
		_deadline = Time.get_ticks_msec() + 500
		_set_status("leaving")
	else:
		_finish_leave()


func _finish_leave() -> void:
	_peer = null
	_leaving = false
	player_token = ""
	_queue.clear()
	_set_status("idle")
	queue_free()


func change_player(civ: String, team: int, color: String) -> void:
	_ready_room_message({"type": "C2S_SET_PLAYER", "civ": civ, "team": team, "color": color})


func set_player_ready(ready: bool) -> void:
	_ready_room_message({"type": "C2S_SET_READY", "ready": ready})


func add_bot() -> void:
	_ready_room_message({"type": "C2S_ADD_BOT"})


func remove_bot(id: String) -> void:
	_ready_room_message({"type": "C2S_REMOVE_BOT", "playerId": id})


func start_match() -> void:
	_ready_room_message({"type": "C2S_START_MATCH"})


func _ready_room_message(message: Dictionary) -> void:
	if status == "connected" and tick < 0:
		_send(message)


func player() -> Dictionary:
	for seat: Dictionary in room.get("players", []):
		if seat.id == player_id:
			return seat
	return {}


func command(order: Dictionary) -> bool:
	if status != "connected" or tick < 0 or _queue.size() >= 32:
		return false
	_queue.append(order)
	_send_command()
	return true


func _open() -> void:
	_joining = true
	_deadline = Time.get_ticks_msec() + 6000
	_peer = WebSocketPeer.new()
	_peer.inbound_buffer_size = 1048576
	if _peer.connect_to_url(_url) != OK:
		_lost("server_unreachable")


func _process(_delta: float) -> void:
	var peer := _peer
	var now := Time.get_ticks_msec()
	if peer == null:
		if status == "reconnecting" and now >= _retry_at:
			if now >= _reconnect_until:
				_stop("reconnect_expired")
			else:
				_open()
		return
	peer.poll()
	var state := peer.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN and _joining:
		_joining = false
		var identity := {"type": "C2S_JOIN"}
		if player_token.is_empty():
			identity.name = _nickname
		else:
			identity.playerToken = player_token
		if not _send(identity):
			_lost("connection_lost")
			return
	while _peer == peer and peer.get_available_packet_count() > 0:
		var payload: Variant = JSON.parse_string(peer.get_packet().get_string_from_utf8())
		if payload is Dictionary:
			_receive(payload)
	if _peer != peer:
		return
	if _leaving:
		if state == WebSocketPeer.STATE_CLOSED or now >= _deadline:
			_finish_leave()
	elif state == WebSocketPeer.STATE_CLOSED or (status != "connected" and now >= _deadline):
		_lost("connection_lost" if status == "connected" else "server_unreachable")
	elif status == "connected" and ((_in_flight > 0 and now >= _command_deadline) \
		or (tick >= 0 and now - _last_delta_at > 4000)):
		reconnect()


func _send(message: Dictionary) -> bool:
	return _peer != null and _peer.get_ready_state() == WebSocketPeer.STATE_OPEN 		and _peer.send_text(JSON.stringify(message)) == OK


func _set_status(value: String) -> void:
	if status != value:
		status = value
		connection_changed.emit()


func _lost(code: String) -> void:
	_peer = null
	if status == "connected":
		reconnect()
		_retry_at = Time.get_ticks_msec() + 350
	elif status == "reconnecting":
		_retry_at = Time.get_ticks_msec() + 1000
	else:
		_stop(code)


func _stop(code: String) -> void:
	_peer = null
	_set_status("failed")
	failed.emit(code)


func _receive(message: Dictionary) -> void:
	match message.get("type"):
		"S2C_FULL_SNAPSHOT":
			_apply_snapshot(message)
		"S2C_LOBBY_STATE":
			room = message.room
			room_changed.emit()
		"S2C_DELTA_STATE":
			if int(message.tick) != tick + 1:
				reconnect()
				return
			tick = int(message.tick)
			_last_delta_at = Time.get_ticks_msec()
			seats = message.get("seats", seats)
			for id: String in message.removed:
				entities.erase(id)
			for entity: Dictionary in message.upserts:
				entities[entity.id] = entity
			delta_received.emit(message)
			_send_command()
		"S2C_COMMAND_ACK":
			if int(message.sequence) == _in_flight:
				_queue.pop_front()
				_in_flight = 0
				last_accepted_tick = int(message.tick)
				next_sequence = int(message.sequence) + 1
				_send_command()
		"S2C_ERROR":
			_apply_error(message)


func _apply_snapshot(message: Dictionary) -> void:
	var snapshot: Variant = message.match
	var replacement := {}
	if snapshot != null:
		for entity: Dictionary in snapshot.entities:
			replacement[entity.id] = entity
	room = message.room
	entities = replacement
	seats = snapshot.get("seats", {}) if snapshot != null else {}
	tick = int(snapshot.tick) if snapshot != null else -1
	bounds = Vector2(snapshot.width, snapshot.height) if snapshot != null else Vector2.ZERO
	pending_commands = snapshot.pendingCommands if snapshot != null else []
	player_id = message.you.playerId
	player_token = message.you.playerToken
	next_sequence = int(message.you.nextSequence)
	last_accepted_tick = int(message.you.lastAcceptedTick)
	if _in_flight > 0 and next_sequence > _in_flight:
		_queue.pop_front()
	_in_flight = 0
	_tick_hint = tick
	_last_delta_at = Time.get_ticks_msec()
	_minimum_target = 0
	_set_status("connected")
	snapshot_received.emit()
	room_changed.emit()
	_send_command()


func _send_command() -> void:
	if _queue.is_empty() or _in_flight > 0 or status != "connected":
		return
	var latest := maxi(tick, _tick_hint)
	var target := maxi(maxi(latest + _lead, last_accepted_tick), _minimum_target)
	if target > latest + 20:
		return
	if not _send({"type": "C2S_COMMAND", "sequence": next_sequence, "tick": target, "command": _queue.front()}):
		reconnect()
		return
	_in_flight = next_sequence
	_command_deadline = Time.get_ticks_msec() + 3000


func _apply_error(message: Dictionary) -> void:
	var code: String = message.code
	if status != "connected":
		_stop(code)
		return
	if not message.has("nextSequence") or _in_flight == 0:
		failed.emit(code)
		return
	_tick_hint = int(message.tick)
	next_sequence = int(message.nextSequence)
	match code:
		"invalid_tick":
			_lead = mini(_lead + 2, 18)
			_minimum_target = 0
		"tick_queue_full":
			_minimum_target = maxi(last_accepted_tick + 1, _tick_hint + _lead)
		"invalid_sequence":
			reconnect()
			return
		_:
			_queue.pop_front()
			failed.emit(code)
	_in_flight = 0
	_send_command()
