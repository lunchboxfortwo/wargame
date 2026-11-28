extends RefCounted

const Actor := preload("actor.gd")
const Grid := preload("grid.gd")


static func board(world, faction: int, ship_id: int, ids: Array) -> void:
	var ship: Actor = world.actors.get(ship_id)
	if not ship or ship.hp <= 0 or ship.faction != faction or not ship.definition.has("capacity"):
		return
	for id in ids:
		var unit: Actor = world.actors.get(id)
		if unit and unit.hp > 0 and unit.faction == faction and unit.is_unit() and not unit.is_naval() and unit.carrier == 0:
			if unit.deploy_state == "packed":
				world.order_units(faction, [id], "board")
				unit.target = ship_id


static func step_board(world, unit: Actor) -> void:
	var ship: Actor = world.actors.get(unit.target)
	if not ship or ship.hp <= 0 or _remaining(world, ship) < int(unit.definition.pop):
		unit.order = "idle"
		return
	var landing := _landing(world, ship, unit.position)
	if landing == Vector2i.MAX:
		return
	if unit.position.distance_to(Vector2(landing)) > 0.18:
		world.travel(unit, Vector2(landing))
		return
	unit.carrier = ship.id
	unit.target = 0
	unit.order = "idle"
	unit.rampart = false
	ship.passengers.append(unit.id)
	world.events.append({"type": "boarded", "id": unit.id, "ship": ship.id})


static func unload(world, faction: int, ship_id: int) -> bool:
	var ship: Actor = world.actors.get(ship_id)
	if not ship or ship.hp <= 0 or ship.faction != faction or not can_unload(world, ship):
		return false
	ship.unload_at = world.tick + int(ship.definition.unboard_ticks)
	return true


static func can_unload(world, ship: Actor) -> bool:
	return ship.unload_at == 0 and not ship.passengers.is_empty() \
		and _landing(world, ship, ship.position, true) != Vector2i.MAX


static func step_unload(world, ship: Actor) -> void:
	var cell := _landing(world, ship, ship.position, true)
	if cell == Vector2i.MAX or ship.passengers.is_empty():
		ship.unload_at = 0
		return
	var unit: Actor = world.actors.get(ship.passengers.pop_front())
	if unit:
		unit.carrier = 0
		unit.position = Vector2(cell)
		unit.cell = cell
		unit.route.clear()
		unit.route_revision = -1
		world.events.append({"type": "unloaded", "id": unit.id, "ship": ship.id})
	ship.unload_at = 0 if ship.passengers.is_empty() else world.tick + int(ship.definition.unboard_ticks)


static func _remaining(world, ship: Actor) -> int:
	var result: int = ship.definition.capacity
	for id in ship.passengers:
		var unit: Actor = world.actors.get(id)
		if unit and unit.hp > 0:
			result -= int(unit.definition.pop)
	return result


static func _landing(world, ship: Actor, from: Vector2, empty := false) -> Vector2i:
	var best := Vector2i.MAX
	var distance := INF
	for cell in Grid.footprint(ship.cell, 3):
		if not world.grid.traversable(cell) or world.grid.occupied.has(cell):
			continue
		if empty and world._unit_at(cell):
			continue
		var point := Vector2(cell)
		if ship.position.distance_squared_to(point) > 8.5:
			continue
		var candidate := point.distance_squared_to(from)
		if candidate < distance:
			best = cell
			distance = candidate
	return best
