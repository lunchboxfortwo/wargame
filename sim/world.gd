extends RefCounted

const Actor := preload("actor.gd")
const Grid := preload("grid.gd")
const Catalog := preload("../data/roster.gd")
const Mining := preload("resource_mine_control.gd")
const Combat := preload("attack_control.gd")
const TICK_SECONDS := 0.1
const MAX_QUEUE := 5
const GATE_ALERT_RADIUS := 2.8

var tick := 0
var accumulator := 0.0
var actors := {}
var factions := {}
var events: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []
var grid: Grid

var _next_id := 1
var _next_projectile := 1


func _init(surface: Callable = _flat_ground) -> void:
	grid = Grid.new(surface, allied)


static func _flat_ground(_cell: Vector2i, naval: bool, _placement: bool) -> bool:
	return not naval


func add_faction(id: int, starting_stock := {}) -> void:
	var stock := {}
	for resource in Catalog.RESOURCES:
		stock[resource] = clampi(starting_stock.get(resource, 0), 0, 500)
	factions[id] = {"stock": stock, "tier": 1, "allies": [id]}


func spawn(kind: String, faction: int, point: Vector2, facing := Vector2.DOWN) -> Actor:
	var definition := Catalog.definition(kind)
	if definition.is_empty() or not factions.has(faction):
		return null
	var actor := _new_actor(kind, faction, point, definition)
	actor.facing = facing
	actor.tags = definition.get("tags", ["Building"]).duplicate()
	if Catalog.WALLS.has(kind):
		actor.tags.append("Wall")
		if kind.begins_with("wooden"):
			actor.tags.append("Fence")
	if kind == "shipyard":
		actor.tags.append("SeaBuilding")
	if kind == "wheat_farm":
		actor.resource = "Food"
	if not actor.is_unit():
		grid.add(actor)
	return actor


func add_source(kind: String, point: Vector2, resource: String, amount: int) -> Actor:
	var actor := _new_actor(kind, -1, point, {"hp": 1, "radius": 0.45})
	actor.tags = ["Organic"] if kind.ends_with("tree") else []
	actor.resource = resource
	actor.supply = amount
	grid.add(actor)
	return actor


func _new_actor(kind: String, faction: int, point: Vector2, definition: Dictionary) -> Actor:
	var actor := Actor.new()
	actor.id = _next_id
	_next_id += 1
	actor.kind = kind
	actor.faction = faction
	actor.definition = definition
	actor.max_hp = definition.hp
	actor.hp = actor.max_hp
	actor.position = point if actor.is_unit() else point.round()
	actor.cell = Vector2i(actor.position.round())
	actors[actor.id] = actor
	return actor


func advance(seconds: float) -> void:
	accumulator += seconds
	while accumulator + 0.0000001 >= TICK_SECONDS:
		accumulator = maxf(0.0, accumulator - TICK_SECONDS)
		step()


func step() -> void:
	tick += 1
	for id in actors.keys():
		var actor: Actor = actors[id]
		if actor.hp <= 0 or actor.faction < 0:
			continue
		if actor.is_unit():
			_step_unit(actor)
		else:
			_step_structure(actor)
	_step_projectiles()
	for id in actors.keys():
		var actor: Actor = actors[id]
		if actor.hp > 0:
			Combat.tick_effects(actor)
		if actor.hp <= 0 or actor.faction < 0 and actor.supply <= 0:
			_remove(actor)


func _step_unit(actor: Actor) -> void:
	if actor.order == "gather" or actor.order == "deliver":
		Mining.step(self, actor)
	elif actor.order == "repair":
		_repair(actor)
	elif actor.order == "move":
		travel(actor, actor.destination)
		if actor.position.distance_to(actor.destination) < 0.12:
			actor.order = "idle"
	elif actor.order != "stop":
		Combat.step(self, actor)


func _repair(worker: Actor) -> void:
	var target: Actor = actors.get(worker.target)
	if not target or target.hp >= target.max_hp:
		worker.order = "idle"
		return
	if worker.position.distance_to(target.position) > target.radius() + 1.2:
		travel(worker, target.position, target.radius() + 1.1)
		return
	Combat.apply_effect(target, "Repairing", 10)


func _step_structure(actor: Actor) -> void:
	if actor.kind == "wheat_farm":
		actor.work_ticks += 1
		if actor.work_ticks == 30:
			actor.work_ticks = 0
			actor.supply = mini(actor.supply + 3, 21)
	if actor.definition.get("gate", false):
		var locked := nearest_enemy(actor, GATE_ALERT_RADIUS) != null
		var open := false
		if not locked:
			for other in actors.values():
				if other.is_unit() and allied(actor.faction, other.faction) and other.hp > 0:
					if actor.position.distance_squared_to(other.position) < 4.0:
						open = true
						break
		if locked != actor.definition.get("locked", false):
			actor.definition = actor.definition.duplicate()
			actor.definition["locked"] = locked
			grid.changed_gate()
		actor.gate_open = open
	if actor.queue.is_empty():
		return
	var entry := actor.queue.front() as Dictionary
	entry.remaining = maxi(0, entry.remaining - 1)
	if entry.remaining > 0:
		return
	var naval: bool = Catalog.UNITS[entry.kind].tags.has("Ship")
	var origin := actor.cell
	for cell in Grid.footprint(origin, int(actor.radius()) + 1):
		if grid.occupied.has(cell) or not grid.traversable(cell, naval):
			continue
		if _unit_at(cell):
			continue
		actor.queue.pop_front()
		var unit := spawn(entry.kind, actor.faction, Vector2(cell))
		events.append({"type": "trained", "id": unit.id, "faction": actor.faction})
		return


func _remove(actor: Actor) -> void:
	actors.erase(actor.id)
	if not actor.is_unit():
		grid.remove(actor)
		if actor.is_wall():
			for unit: Actor in actors.values():
				if unit.rampart and unit.cell == actor.cell:
					unit.rampart = false
					unit.route_revision = -1
					unit.route.clear()
		if actor.definition.has("storage"):
			var stock: Dictionary = factions[actor.faction].stock
			for resource in stock:
				stock[resource] = mini(stock[resource], storage_cap(actor.faction))
	events.append({"type": "removed", "id": actor.id})


func storage_cap(faction: int) -> int:
	var cap := 500
	for actor in actors.values():
		if actor.faction == faction and actor.hp > 0:
			cap += actor.definition.get("storage", 0)
	return cap


func stock(faction: int) -> Dictionary:
	return factions[faction].stock


func deposit(faction: int, resource: String, quantity: int) -> int:
	var balances := stock(faction)
	if not balances.has(resource):
		return 0
	var amount := clampi(quantity, 0, maxi(0, storage_cap(faction) - balances[resource]))
	balances[resource] += amount
	return amount


func population(faction: int) -> Vector3i:
	var result := Vector3i.ZERO
	for actor in actors.values():
		if actor.faction != faction or actor.hp <= 0:
			continue
		if actor.is_unit():
			result.x += actor.definition.pop
		else:
			result.y += actor.definition.get("pop", 0)
			for entry in actor.queue:
				result.z += Catalog.UNITS[entry.kind].pop
	return result


func can_pay(faction: int, cost: Dictionary) -> bool:
	var balances := stock(faction)
	for resource in cost:
		if balances[resource] < cost[resource]:
			return false
	return true


func _spend(faction: int, cost: Dictionary) -> void:
	var balances := stock(faction)
	for resource in cost:
		balances[resource] -= cost[resource]


func exchange(market_id: int, faction: int, resource: String, buy: bool) -> bool:
	var market: Actor = actors.get(market_id)
	if not market or market.kind != "market" or market.faction != faction or not Catalog.MARKET.has(resource):
		return false
	var rate: Array = Catalog.MARKET[resource]
	var debit := "Gold" if buy else resource
	var credit := resource if buy else "Gold"
	var price: int = rate[0] if buy else 10
	var amount: int = 10 if buy else rate[1]
	if stock(faction)[credit] + amount > storage_cap(faction) or not can_pay(faction, {debit: price}):
		return false
	_spend(faction, {debit: price})
	deposit(faction, credit, amount)
	return true


func train(building_id: int, faction: int, kind: String) -> bool:
	var building: Actor = actors.get(building_id)
	if not building or building.faction != faction or building.queue.size() >= MAX_QUEUE:
		return false
	if not kind in building.definition.get("trains", []):
		return false
	var definition: Dictionary = Catalog.UNITS[kind]
	var pop := population(faction)
	if pop.x + pop.z + definition.pop > pop.y or not can_pay(faction, definition.cost):
		return false
	_spend(faction, definition.cost)
	building.queue.append({"kind": kind, "remaining": definition.ticks})
	return true


func preview(faction: int, kind: String, start: Vector2i, end: Vector2i) -> Dictionary:
	var definition := Catalog.definition(kind)
	var tiles: Array[Dictionary] = []
	var total := {}
	var affordable := true
	if not definition.has("cost") or Catalog.UNITS.has(kind):
		return {"tiles": tiles, "cost": total, "valid": false}
	var walls := Catalog.WALLS.has(kind)
	var walked: Array[Vector2i] = [end]
	if walls:
		walked = Grid.line(start, end)
	var reserved := {}
	var count := 0
	for actor in actors.values():
		if actor.faction == faction and actor.kind == kind and actor.hp > 0:
			count += 1
	for index in walked.size():
		var cell: Vector2i = walked[index]
		var piece := kind
		var axis := Vector2i.RIGHT
		if walked.size() > 1:
			axis = walked[mini(index + 1, walked.size() - 1)] - walked[maxi(index - 1, 0)]
			if axis.x != 0 and axis.y != 0 and kind.ends_with("_segment"):
				piece = kind.replace("_segment", "_corner")
		var facing := Vector2.RIGHT if axis.x == 0 else Vector2.DOWN
		if piece.ends_with("_corner") and index > 0 and index + 1 < walked.size():
			var corner: Vector2i = (walked[index - 1] - cell) + (walked[index + 1] - cell)
			# The model's corner arms point along +X and +Z.
			facing = {Vector2i(1, 1): Vector2.DOWN, Vector2i(1, -1): Vector2.RIGHT,
				Vector2i(-1, -1): Vector2.UP, Vector2i(-1, 1): Vector2.LEFT}.get(corner, facing)
		var spec := Catalog.definition(piece)
		for resource in spec.cost:
			total[resource] = total.get(resource, 0) + spec.cost[resource]
		var reason := _placement_reason(faction, cell, spec, walls, piece == "shipyard", reserved)
		if reason.is_empty() and count + index >= spec.get("limit", 999):
			reason = "Building limit reached"
		if reason.is_empty() and not can_pay(faction, total):
			reason = "Insufficient resources"
		tiles.append({"cell": cell, "kind": piece, "facing": facing, "valid": reason.is_empty(), "reason": reason})
		affordable = affordable and reason.is_empty()
		reserved[cell] = true
	return {"tiles": tiles, "cost": total, "valid": affordable and not tiles.is_empty()}


func _placement_reason(faction: int, cell: Vector2i, definition: Dictionary, walls: bool,
		naval: bool, reserved: Dictionary) -> String:
	for point in Grid.footprint(cell, definition.get("radius", 0)):
		if not grid.traversable(point, naval, true):
			return "Unsuitable ground"
		if grid.occupied.has(point) or reserved.has(point) or _unit_at(point):
			return "Occupied tile"
	var base_distance := INF
	var army_distance := INF
	var enemy_distance := INF
	for actor in actors.values():
		if actor.faction < 0 or actor.hp <= 0:
			continue
		var distance: float = actor.position.distance_to(Vector2(cell))
		if allied(faction, actor.faction):
			if actor.kind == "keep":
				base_distance = minf(base_distance, distance)
			elif actor.is_unit() and actor.kind != "peasant":
				army_distance = minf(army_distance, distance)
		else:
			enemy_distance = minf(enemy_distance, distance)
	var at_base := base_distance <= (28.0 if walls else 25.0)
	if not at_base and army_distance > (12.0 if walls else 6.0):
		return "Too far from keep or army"
	if enemy_distance < (14.0 if at_base else 20.0):
		return "Too close to the enemy"
	return ""


func build(faction: int, kind: String, start: Vector2i, end: Vector2i) -> bool:
	var plan := preview(faction, kind, start, end)
	if not plan.valid:
		return false
	_spend(faction, plan.cost)
	for tile in plan.tiles:
		spawn(tile.kind, faction, Vector2(tile.cell), tile.facing)
	return true


func _unit_at(cell: Vector2i) -> bool:
	for actor in actors.values():
		if actor.is_unit() and actor.hp > 0 and actor.cell == cell:
			return true
	return false


func ally(first: int, second: int) -> void:
	if first != second and not allied(first, second):
		factions[first].allies.append(second)
		factions[second].allies.append(first)
		grid.changed_gate()


func allied(first: int, second: int) -> bool:
	return factions.has(first) and second in factions[first].allies


func wall_at(cell: Vector2i) -> Actor:
	var wall: Actor = grid.occupied.get(cell)
	return wall if wall and wall.is_wall() else null


func order_units(faction: int, ids: Array, order: String, point := Vector2.ZERO, target_id := 0) -> void:
	var target: Actor = actors.get(target_id)
	var units: Array[Actor] = []
	for id in ids:
		var actor: Actor = actors.get(id)
		if actor and actor.faction == faction and actor.is_unit():
			units.append(actor)
	var width := ceili(sqrt(float(units.size())))
	for index in units.size():
		var actor := units[index]
		actor.route.clear()
		actor.route_revision = -1
		actor.target = 0
		actor.attack_state = "idle"
		actor.order = order
		@warning_ignore("integer_division")
		var offset := Vector2(index % width - (width - 1) * 0.5, index / width)
		var spacing := 3.0 if actor.is_naval() or actor.tags.has("SiegeWeapon") else 1.6
		actor.destination = point + offset * spacing
		if grid.occupied.has(Vector2i(point.round())):
			actor.destination = point
		if order == "attack" and target and target.faction >= 0 and not allied(faction, target.faction):
			actor.target = target_id
		if order == "repair":
			if actor.kind == "peasant" and target and allied(faction, target.faction):
				actor.target = target_id
			else:
				actor.order = "idle"
		if order == "gather" and actor.kind == "peasant":
			if target and target.resource != "" and (target.faction < 0 or allied(faction, target.faction)):
				actor.source = target_id
				actor.order = "deliver" if actor.carry > 0 and actor.resource != target.resource else "gather"
			else:
				actor.source = 0
		elif order == "gather":
			actor.order = "idle"


func nearest_source(actor: Actor) -> Actor:
	var best: Actor
	var distance := INF
	for source in actors.values():
		if source.resource.is_empty() or source.is_unit() or source.supply <= 0:
			continue
		if source.faction >= 0 and not allied(actor.faction, source.faction):
			continue
		if actor.carry > 0 and source.resource != actor.resource:
			continue
		var candidate: float = actor.position.distance_squared_to(source.position)
		if candidate < distance:
			distance = candidate
			best = source
	return best


func nearest_storage(actor: Actor) -> Actor:
	var best: Actor
	var distance := INF
	for storehouse in actors.values():
		if storehouse.faction != actor.faction or not storehouse.definition.get("drop_off", false):
			continue
		var candidate: float = actor.position.distance_squared_to(storehouse.position)
		if candidate < distance:
			distance = candidate
			best = storehouse
	return best


func nearest_enemy(actor: Actor, reach: float) -> Actor:
	var best: Actor
	var distance := INF
	for other in actors.values():
		if other.faction < 0 or other.hp <= 0 or allied(actor.faction, other.faction):
			continue
		var candidate: float = actor.position.distance_to(other.position) - other.radius()
		if candidate <= reach and candidate < distance:
			distance = candidate
			best = other
	return best


func travel(actor: Actor, destination: Vector2, reach := 0.0) -> void:
	var goal := Vector2i(destination.round())
	if actor.route_revision != grid.revision or actor.route_goal != goal or actor.route.is_empty() and tick >= actor.route_retry:
		actor.route = grid.path(actor, destination, reach)
		actor.route_goal = goal
		actor.route_revision = grid.revision
		actor.route_retry = tick + 8
	if actor.route.is_empty():
		return
	var speed: float = actor.definition.speed * (0.5 if actor.effects.has("Stun") else 1.0)
	var remaining := speed * TICK_SECONDS
	while remaining > 0.0001 and not actor.route.is_empty():
		var waypoint := actor.route[0]
		var offset := waypoint - actor.position
		var distance := offset.length()
		if distance > 0.0001:
			actor.facing = offset / distance
			actor.position = actor.position.move_toward(waypoint, remaining)
		remaining -= distance
		if actor.position.is_equal_approx(waypoint):
			actor.route.remove_at(0)
	actor.cell = Vector2i(actor.position.round())
	var wall := wall_at(actor.cell)
	actor.rampart = wall != null and allied(wall.faction, actor.faction) and not wall.definition.get("gate", false)


func idle_workers(faction: int) -> Array:
	var ids := []
	for actor in actors.values():
		if actor.faction == faction and actor.kind == "peasant" and actor.order in ["idle", "stop"]:
			ids.append(actor.id)
	return ids


func strike(source: Actor, target: Actor, attack: Dictionary) -> void:
	var speed: float = attack.get("projectile", 0.0)
	if speed == 0.0:
		_hit(source.faction, target, attack)
		events.append({"type": "melee", "source": source.id, "at": target.position, "direction": source.facing})
		return
	var shot: Dictionary
	for candidate in projectiles:
		if not candidate.active:
			shot = candidate
			break
	if shot.is_empty():
		shot = {}
		projectiles.append(shot)
	var duration := maxi(2, ceili(source.position.distance_to(target.position) / speed / TICK_SECONDS))
	shot.merge({"id": _next_projectile, "active": true, "source": source.id, "target": target.id,
		"faction": source.faction, "attack": attack, "start": source.position, "end": target.position,
		"elapsed": 0, "duration": duration}, true)
	_next_projectile += 1
	events.append({"type": "launch", "source": source.id, "siege": attack.has("arc")})


func _step_projectiles() -> void:
	for shot in projectiles:
		if not shot.active:
			continue
		shot.elapsed += 1
		var target: Actor = actors.get(shot.target)
		var splash: float = shot.attack.get("splash", 0.0)
		if splash == 0.0 and target:
			shot.end = target.position
		if shot.elapsed < shot.duration:
			continue
		if splash > 0.0:
			for other in actors.values():
				if other.position.distance_to(shot.end) <= splash + other.radius():
					_hit(shot.faction, other, shot.attack)
		elif target:
			_hit(shot.faction, target, shot.attack)
		events.append({"type": "impact", "at": shot.end, "siege": splash > 0.0,
			"direction": (shot.start - shot.end).normalized()})
		shot.active = false


func _hit(faction: int, target: Actor, attack: Dictionary) -> void:
	if target.hp <= 0 or target.faction < 0 or allied(faction, target.faction):
		return
	var damage := Combat.damage(attack, target.tags, target.rampart)
	target.hp = maxi(0, target.hp - damage)
	if attack.has("effect") and damage > 0:
		Combat.apply_effect(target, attack.effect, 50)
