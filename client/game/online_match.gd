extends "battlefield.gd"

signal leave_requested

const Session := preload("res://net/online_session.gd")
const UI := preload("res://ui/online_controls.gd")
const Grid := preload("res://sim/grid.gd")
const MODELS := {"villager": "peasant", "scout": "light_cavalry", "farm": "wheat_farm"}

var session: Session
var _owner_factions := {}
var _own_faction := -1
var _opposing_team := false
var _scale := Vector2.ONE
var _skew := 0.0
var _result := ""
var _notice := ""
var _notice_until := 0


func _ready() -> void:
	online = true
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
	_snapshot()
	frame_match()
	hud = Hud.new()
	hud.game = self
	hud.layer = 2
	add_child(hud)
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
	_sync_seats()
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
	_sync_seats()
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
		actor.hp = int(record.hp)
		actor.cooldown = float(record.nextAttackTick)
		actor.order = _order_name(record)
	for id: String in delta.removed:
		world.actors.erase(int(id))
	for outcome: Dictionary in delta.commands:
		if outcome.result == "ok" and outcome.command.kind == "Build":
			Audio.play("build")
		elif outcome.playerId == session.player_id and outcome.result != "ok":
			_error(outcome.result)
	_prune_selection()
	_check_result()
	if not plan.is_empty():
		_update_plan()
	_refresh_hud()


func _actor_from_record(record: Dictionary) -> Actor:
	var actor := Actor.new()
	actor.id = int(record.id)
	actor.kind = MODELS.get(record.kind, record.kind)
	actor.faction = int(_owner_factions[record.ownerId])
	actor.position = _world_point(Vector2(record.x, record.z))
	actor.facing = Vector2.RIGHT if actor.position.x < 0 else Vector2.LEFT
	if record.has("facing"):
		actor.facing = Vector2(record.facing[0], record.facing[1])
	actor.definition = (Catalog.definition(actor.kind) if actor.kind in ["peasant", "light_cavalry"]
		else world.definition(actor.faction, actor.kind)).duplicate()
	if actor.is_unit():
		actor.definition.speed *= 1.5 if session.room.gameSpeed == "fast" else 1.0
	actor.tags = actor.definition.get("tags", ["Building"]).duplicate()
	if Catalog.WALLS.has(actor.kind):
		actor.tags.append("Wall")
	actor.hp = int(record.hp)
	actor.max_hp = int(record.maxHp)
	actor.cooldown = float(record.nextAttackTick)
	actor.order = _order_name(record)
	return actor


func _order_name(record: Dictionary) -> String:
	if record.order == null:
		return "idle"
	return "build" if record.order.kind == "BuildSite" else String(record.order.kind).to_lower()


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
	open_menu("")
	super._select(ids)
	_refresh_hud()


func _tap(screen: Vector2) -> void:
	if session.status != "connected" or not _result.is_empty():
		return
	if not placement_kind.is_empty():
		return
	var actor := _pick_actor(screen)
	if actor and actor.faction == _own_faction:
		_select_tap(actor, screen)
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


func _sync_seats() -> void:
	for id: String in session.seats:
		if not _owner_factions.has(id):
			continue
		var seat: Dictionary = session.seats[id]
		var faction: Dictionary = world.factions[_owner_factions[id]]
		for resource: String in Catalog.RESOURCES:
			faction.stock[resource] = int(seat.stock[resource])
		faction.upgrade_end = int(seat.upgradeEnd)
		if faction.tier != int(seat.tier):
			faction.tier = int(seat.tier)
			faction.definitions.clear()


func supports_building(kind: String) -> bool:
	return has_stock() or kind in ["house", "wheat_farm"]


func has_stock() -> bool:
	return session.seats.has(session.player_id)


func upgrade() -> void:
	if has_stock() and is_playing():
		session.command({"kind": "Upgrade"})


func is_playing() -> bool:
	return _result.is_empty() and session.status == "connected"


func _update_plan() -> void:
	var end := Vector2i(_server_point(Vector2(_preview_end)).round())
	var wall := Catalog.WALLS.has(placement_kind)
	var start := Vector2i(_server_point(Vector2(_preview_start)).round()) if wall else end
	var cells: Array[Vector2i] = [end]
	if wall:
		cells = Grid.line(start, end)
	var reason := ""
	if not is_playing():
		reason = "Match is disconnected"
	elif not world.find_builder(_own_faction, _world_point(Vector2(start))):
		reason = "No available Villager"
	elif cells.size() > 48:
		reason = "Wall line is too long"
	var costs := {}
	var tiles := []
	var counts := {}
	var valid := reason.is_empty()
	for index in cells.size():
		var kind := placement_kind
		var axis := cells[mini(index + 1, cells.size() - 1)] - cells[maxi(index - 1, 0)]
		if axis.x != 0 and axis.y != 0 and kind.ends_with("_segment"):
			kind = kind.replace("_segment", "_corner")
		var cell := cells[index]
		var point := _world_point(Vector2(cell))
		var spec := world.definition(_own_faction, kind)
		var tile_reason := reason
		if tile_reason.is_empty():
			tile_reason = _placement_error(cell, point, kind, spec, counts)
		for resource in spec.get("cost", {}) if has_stock() else {}:
			costs[resource] = costs.get(resource, 0) + spec.cost[resource]
		if tile_reason.is_empty() and not world.can_pay(_own_faction, costs):
			tile_reason = "Insufficient resources"
		tiles.append({"cell": point, "kind": kind, "valid": tile_reason.is_empty(), "reason": tile_reason})
		valid = valid and tile_reason.is_empty()
	plan = {"tiles": tiles, "cost": costs, "valid": valid}
	battle.show_plan(plan)


func _placement_error(cell: Vector2i, point: Vector2, kind: String, spec: Dictionary, counts: Dictionary) -> String:
	if not supports_building(kind) or not world.available(_own_faction, kind):
		return "Building unavailable"
	if Vector2(cell) != Vector2(cell).clamp(Vector2.ZERO, session.bounds):
		return "Unsuitable ground"
	var naval := kind == "shipyard"
	for tile in Grid.footprint(Vector2i(point.round()), spec.get("radius", 0)):
		if not map.walkable(tile, naval, true):
			return "Unsuitable ground"
		if spec.get("tower", false) and not Catalog.WALLS.has(kind) and map.tower_ramp(tile):
			return "Ramp passage"
	var near_keep := false
	if not counts.has(kind):
		counts[kind] = 0
		for actor: Actor in world.actors.values():
			if actor.faction == _own_faction and actor.kind == kind:
				counts[kind] += 1
	if counts[kind] >= spec.get("limit", 999):
		return "Building limit reached"
	counts[kind] += 1
	for record: Dictionary in session.entities.values():
		var distance := Vector2(record.x, record.z).distance_to(Vector2(cell))
		if record.kind == "keep" and record.ownerId == session.player_id and distance <= 25.0:
			near_keep = true
		if distance < maxf(1.0, spec.get("radius", 0)):
			return "Occupied tile"
	return "" if near_keep else "Too far from Keep"


func _commit_placement() -> bool:
	var target := _server_point(Vector2(_preview_end)).round()
	var wall := Catalog.WALLS.has(placement_kind)
	var start := _server_point(Vector2(_preview_start)).round() if wall else target
	var builder := world.find_builder(_own_faction, _world_point(start))
	if not builder or not is_playing():
		return false
	var command := {"kind": "Build", "builderId": str(builder.id),
		"building": "farm" if placement_kind == "wheat_farm" else placement_kind,
		"x": int(target.x), "z": int(target.y)}
	if wall:
		command.start = {"x": int(start.x), "z": int(start.y)}
	return session.command(command)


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
	open_menu("")
	camera.set_process_input(false)
	camera.set_process_unhandled_input(false)


func _connection() -> void:
	if session.status == "connected":
		_notice = ""
		_notice_until = 0
	_refresh_hud()


func _error(code: String) -> void:
	_notice = UI.error_caption(code)
	_notice_until = Time.get_ticks_msec() + 3500 if session.status == "connected" else 0
	_refresh_hud()


func online_status() -> String:
	if not _result.is_empty():
		return _result
	if not _notice.is_empty():
		return _notice
	return "Room %s · %s" % [session.room.code, UI.status_caption(session.status)]


func _refresh_hud() -> void:
	if hud:
		hud.refresh()
