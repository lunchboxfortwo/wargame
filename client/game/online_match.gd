extends "battlefield.gd"

signal leave_requested

const Catalog := preload("res://data/roster.gd")
const Session := preload("res://net/online_session.gd")
const UI := preload("res://ui/online_controls.gd")
const Hud := preload("res://ui/map_hud.gd")
const MODELS := {"keep": "keep", "villager": "peasant", "scout": "light_cavalry", "house": "house", "farm": "wheat_farm"}

var session: Session
var _owner_factions := {}
var _own_faction := -1
var _opposing_team := false
var _scale := Vector2.ONE
var _skew := 0.0
var _building := ""
var _result := ""
var _notice := ""
var _notice_until := 0
var _controls: CanvasLayer
var _top: PanelContainer
var _bottom: PanelContainer
var _room_status: Label
var _detail: Label
var _pan: Button
var _house: Button
var _farm: Button
var _cancel: Button
var _retry: Button


func _ready() -> void:
	world = World.new()
	# The online maps use centered world coordinates. Keep the starting seats on land.
	match map.map_id:
		"archipelago_river":
			_scale = Vector2(1.0, 0.44)
			_skew = 0.16
		"twin_castles":
			_scale = Vector2(1.15, 0.50)
		_:
			_scale = Vector2(1.0, 0.48)
	for color: String in Session.COLORS:
		map.models.colors[Session.COLORS.find(color)] = Color(color)
	var me := session.player()
	for seat: Dictionary in session.room.players:
		var faction: int = Session.COLORS.find(seat.color)
		_owner_factions[seat.id] = faction
		world.add_faction(faction, {}, seat.resolvedCiv)
		if seat.id == session.player_id:
			_own_faction = faction
		_opposing_team = _opposing_team or seat.team != me.team
	for seat: Dictionary in session.room.players:
		if seat.team == me.team:
			world.ally(_own_faction, _owner_factions[seat.id])
	_open_battlefield()
	_open_hud()
	_snapshot()
	for actor: Actor in world.actors.values():
		if actor.faction == _own_faction and actor.kind == "keep":
			camera.frame(actor.position + Vector2(4, 0) * -signf(actor.position.x), 27.0, true)
			break
	session.snapshot_received.connect(_snapshot)
	session.delta_received.connect(_delta)
	session.connection_changed.connect(_connection)
	session.failed.connect(_error)


func _exit_tree() -> void:
	if is_instance_valid(session):
		session.snapshot_received.disconnect(_snapshot)
		session.delta_received.disconnect(_delta)
		session.connection_changed.disconnect(_connection)
		session.failed.disconnect(_error)


func _process(delta: float) -> void:
	battle.sync(delta)
	if _notice_until > 0 and Time.get_ticks_msec() >= _notice_until:
		_notice = ""
		_notice_until = 0
		_refresh_hud()


func _snapshot() -> void:
	var replacement := {}
	for record: Dictionary in session.entities.values():
		var actor := _actor_from_record(record)
		replacement[actor.id] = actor
	world.actors = replacement
	world.events.clear()
	world.tick = session.tick
	_prune_selection()
	battle.sync(100.0)
	_check_result()
	_refresh_hud()


func _delta(delta: Dictionary) -> void:
	world.tick = session.tick
	var selection_changed := false
	for record: Dictionary in delta.upserts:
		var id := int(record.id)
		var actor: Actor = world.actors.get(id)
		if actor == null:
			world.actors[id] = _actor_from_record(record)
			continue
		var point := _world_point(Vector2(record.x, record.z))
		var travel := point - actor.position
		if travel.length_squared() > 0.00001:
			actor.facing = travel.normalized()
		var target: Actor = world.actors.get(int(record.order.targetId)) 			if record.order != null and record.order.kind == "Attack" else null
		if target and int(record.nextAttackTick) > int(actor.cooldown):
			var direction := actor.position.direction_to(target.position)
			actor.facing = direction if direction != Vector2.ZERO else actor.facing
			world.events.append({"type": "melee", "source": id, "kind": actor.kind,
				"at": target.position, "direction": actor.facing})
		actor.position = point
		selection_changed = selection_changed or (actor.hp != int(record.hp) and id in selected)
		actor.hp = int(record.hp)
		actor.cooldown = float(record.nextAttackTick)
	for id: String in delta.removed:
		world.actors.erase(int(id))
	for outcome: Dictionary in delta.commands:
		if outcome.result == "ok" and outcome.command.kind == "Build":
			Audio.play("build")
		elif outcome.playerId == session.player_id and outcome.result != "ok":
			_error(outcome.result)
	_prune_selection()
	_check_result()
	if selection_changed:
		_refresh_hud()


func _actor_from_record(record: Dictionary) -> Actor:
	var actor := Actor.new()
	actor.id = int(record.id)
	actor.kind = MODELS[record.kind]
	actor.faction = int(_owner_factions[record.ownerId])
	actor.position = _world_point(Vector2(record.x, record.z))
	actor.facing = Vector2.RIGHT if actor.position.x < 0 else Vector2.LEFT
	actor.definition = Catalog.definition(actor.kind).duplicate()
	if actor.is_unit():
		actor.definition.speed *= 1.5 if session.room.gameSpeed == "fast" else 1.0
	actor.tags = actor.definition.get("tags", ["Building"])
	actor.hp = int(record.hp)
	actor.max_hp = int(record.maxHp)
	actor.cooldown = float(record.nextAttackTick)
	return actor


func _world_point(point: Vector2) -> Vector2:
	var mapped := (point - session.bounds * 0.5) * _scale
	mapped.y += mapped.x * _skew + 1.0
	return mapped


func _server_point(point: Vector2) -> Vector2:
	var mapped := Vector2(point.x, point.y - point.x * _skew - 1.0)
	return mapped / _scale + session.bounds * 0.5


func _controlled_faction() -> int:
	return _own_faction


func _prune_selection() -> void:
	var active := selected.filter(func(id): return world.actors.has(id))
	if active != selected:
		_select(active)


func _select(ids: Array) -> void:
	_cancel_build()
	super._select(ids)
	_refresh_hud()


func _tap(screen: Vector2) -> void:
	if session.status != "connected" or not _result.is_empty():
		return
	if not _building.is_empty():
		_place(screen)
		return
	var actor := _pick_actor(screen)
	if actor and actor.faction == _own_faction:
		_select([actor.id])
		return
	var units := []
	for id in selected:
		if world.actors.has(id) and world.actors[id].is_unit():
			units.append(str(id))
	if units.is_empty():
		_select([])
		return
	if actor and not world.allied(_own_faction, actor.faction):
		if session.command({"kind": "Attack", "unitIds": units, "targetId": str(actor.id)}):
			battle.pulse(actor.position, true)
			Audio.play("order")
		return
	var point: Vector2 = map.pick_ground(screen)
	var target := _server_point(point).clamp(Vector2.ZERO, session.bounds)
	if session.command({"kind": "Move", "unitIds": units, "x": target.x, "z": target.y}):
		battle.pulse(_world_point(target), false)
		Audio.play("order")


func _builder() -> Actor:
	for id in selected:
		var actor: Actor = world.actors.get(id)
		if actor and actor.kind == "peasant":
			return actor
	return null


func _choose_build(kind: String) -> void:
	_building = kind
	_refresh_hud()


func _cancel_build() -> void:
	_building = ""
	_refresh_hud()


func _place(screen: Vector2) -> void:
	var builder := _builder()
	var point: Vector2 = map.pick_ground(screen)
	var target := _server_point(point).round()
	if not builder or target != target.clamp(Vector2.ZERO, session.bounds) 		or not map.walkable(Vector2i(_world_point(target).round()), false, true):
		_error("invalid_placement")
		return
	if session.command({"kind": "Build", "builderId": str(builder.id), "building": _building,
			"x": int(target.x), "z": int(target.y)}):
		battle.pulse(_world_point(target), false)
		_cancel_build()


func _check_result() -> void:
	if not _opposing_team or not _result.is_empty():
		return
	var allied_keep := false
	var enemy_keep := false
	for actor: Actor in world.actors.values():
		if actor.kind != "keep":
			continue
		if world.allied(_own_faction, actor.faction):
			allied_keep = true
		else:
			enemy_keep = true
	if allied_keep and enemy_keep:
		return
	_result = "Victory" if allied_keep else ("Defeat" if enemy_keep else "Draw")
	if allied_keep or enemy_keep:
		Audio.play("victory" if allied_keep else "defeat")
	_cancel_build()
	camera.set_process_input(false)
	camera.set_process_unhandled_input(false)


func _open_hud() -> void:
	_controls = CanvasLayer.new()
	_controls.layer = 2
	add_child(_controls)
	var height := Hud.touch_height(get_viewport(), get_window())
	_top = UI.panel(_controls, 11, 7)
	_bottom = UI.panel(_controls, 11, 7)
	var header := UI.row(_top, 8)
	var titles := UI.column(header, 0)
	titles.custom_minimum_size.x = 158
	UI.label(titles, "Room " + session.room.code, 23, Hud.INK, true)
	_room_status = UI.label(titles, "", 15, Hud.AMBER)
	_retry = UI.button(header, "Reconnect", session.reconnect, height)
	_retry.hide()
	Audio.toggle_button(UI.button(header, "Audio On", Callable(), height, 104.0))
	UI.button(header, "Leave", func(): leave_requested.emit(), height, 68.0)
	var orders := UI.row(_bottom, 8)
	_pan = UI.button(orders, "Pan", _toggle_pan, height, 68.0)
	_detail = UI.label(orders, "", 17)
	_detail.custom_minimum_size.x = 310
	_detail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_house = UI.button(orders, "Build House", _choose_build.bind("house"), height)
	_farm = UI.button(orders, "Build Farm", _choose_build.bind("farm"), height)
	_cancel = UI.button(orders, "Cancel", _cancel_build, height)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _toggle_pan() -> void:
	camera.pan_mode = not camera.pan_mode
	_pan.text = "Select" if camera.pan_mode else "Pan"


func _connection() -> void:
	if session.status == "connected":
		_notice = ""
		_notice_until = 0
	_refresh_hud()


func _error(code: String) -> void:
	_notice = UI.error_caption(code)
	_notice_until = Time.get_ticks_msec() + 3500 if session.status == "connected" else 0
	_refresh_hud()


func _refresh_hud() -> void:
	if not _detail:
		return
	_room_status.text = UI.status_caption(session.status)
	_retry.visible = session.status == "failed"
	var playing := _result.is_empty() and session.status == "connected"
	_pan.disabled = not playing
	_house.visible = playing and _building.is_empty() and _builder() != null
	_farm.visible = _house.visible
	_cancel.visible = playing and not _building.is_empty()
	_detail.text = "Drag to select your troops"
	if not _result.is_empty():
		_detail.text = _result
	elif not _notice.is_empty():
		_detail.text = _notice
	elif not _building.is_empty():
		_detail.text = "Tap a tile for your %s" % _building
	elif selected.size() > 1:
		_detail.text = "%d units selected" % selected.size()
	elif selected.size() == 1:
		var actor: Actor = world.actors[selected[0]]
		var name: String = {"peasant": "Villager", "light_cavalry": "Scout"}.get(actor.kind, Catalog.caption(actor.kind))
		_detail.text = "%s  ·  %d/%d HP" % [name, actor.hp, actor.max_hp]
	_position_hud()


func _layout() -> void:
	if not is_inside_tree():
		return
	var height := Hud.touch_height(get_viewport(), get_window())
	var theme := UI.theme_for(height)
	for panel in [_top, _bottom]:
		panel.theme = theme
		UI.resize_targets(panel, height)
	_position_hud()


func _position_hud() -> void:
	if not is_inside_tree():
		return
	var safe := Hud.safe_area(get_viewport(), get_window()).grow(-16)
	_top.reset_size()
	_bottom.reset_size()
	_top.position = safe.position
	_bottom.position = Vector2(safe.position.x, safe.end.y - _bottom.size.y)
