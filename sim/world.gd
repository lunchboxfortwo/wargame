extends RefCounted

const Actor := preload("actor.gd")
const Grid := preload("grid.gd")
const Catalog := preload("../data/roster.gd")
const Civs := preload("../data/civilizations.gd")
const Transport := preload("transport.gd")
const Mining := preload("resource_mine_control.gd")
const Combat := preload("attack_control.gd")
const TICK_SECONDS := 0.1
const MAX_QUEUE := 5
const GATE_ALERT_RADIUS := 2.8
const BEACON_RADIUS := 4.5
const BEACON_CAPTURE_TICKS := 40
const BEACON_HOLD_TICKS := 1800

var tick := 0
var accumulator := 0.0
var actors := {}
var factions := {}
var events: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []
var grid: Grid
var controllers: Array = []
var match_result := -1
var beacons: Array[Dictionary] = []
var beacon_hold_owner := -1
var beacon_hold_ticks := 0
var beacon_victory := false
var _keeps := {}
var _tower_ramp: Callable

var _next_id := 1
var _next_projectile := 1


func _init(surface: Callable = _flat_ground, tower_ramp := Callable()) -> void:
	grid = Grid.new(surface, allied)
	_tower_ramp = tower_ramp


static func _flat_ground(_cell: Vector2i, naval: bool, _placement: bool) -> bool:
	return not naval


func add_faction(id: int, starting_stock := {}, civ_id := "", playable := true) -> void:
	var stock := {}
	for resource in Catalog.RESOURCES:
		stock[resource] = clampi(starting_stock.get(resource, 0), 0, 500)
	factions[id] = {"stock": stock, "tier": 1, "allies": [id], "civ_id": civ_id,
		"civ": Civs.config(civ_id), "upgrade_end": 0, "definitions": {}, "market_trades": {}, "playable": playable}


func add_beacon(label: String, point: Vector2) -> void:
	beacons.append({"name": label, "position": point, "owner": -1, "challenger": -1,
		"capture_progress": 0.0, "income_ticks": 0, "contested": false})


func _step_beacons() -> void:
	for beacon in beacons:
		var present := -1
		beacon.contested = false
		for actor: Actor in actors.values():
			if actor.faction < 0 or not actor.is_unit() or actor.is_naval() or actor.carrier != 0:
				continue
			if not factions[actor.faction].playable or actor.position.distance_squared_to(beacon.position) > BEACON_RADIUS ** 2:
				continue
			if present >= 0 and present != actor.faction:
				beacon.contested = true
				break
			present = actor.faction
		if not beacon.contested:
			if present < 0 or present == beacon.owner:
				beacon.challenger = -1
				beacon.capture_progress = 0.0
			else:
				if beacon.challenger != present:
					beacon.challenger = present
					beacon.capture_progress = 0.0
				beacon.capture_progress += 1.0 / BEACON_CAPTURE_TICKS
				if is_equal_approx(beacon.capture_progress, 1.0):
					# An enemy-held beacon must be neutralized before it can be claimed.
					beacon.owner = present if beacon.owner < 0 else -1
					beacon.capture_progress = 0.0
					beacon.income_ticks = 0
					continue
		if beacon.owner >= 0:
			beacon.income_ticks += 1
			if beacon.income_ticks == 10:
				deposit(beacon.owner, "Gold", 2)
				beacon.income_ticks = 0

	var owner: int = beacons[0].owner
	if owner >= 0 and beacons.all(func(beacon: Dictionary) -> bool: return beacon.owner == owner):
		if beacon_hold_owner != owner:
			beacon_hold_owner = owner
			beacon_hold_ticks = BEACON_HOLD_TICKS
		else:
			beacon_hold_ticks -= 1
			if beacon_hold_ticks == 0:
				beacon_victory = true
				match_result = owner
	else:
		beacon_hold_owner = -1
		beacon_hold_ticks = 0


func definition(faction: int, kind: String) -> Dictionary:
	if not factions.has(faction):
		return {}
	var state: Dictionary = factions[faction]
	if state.civ.is_empty():
		return Catalog.definition(kind)
	var definitions: Dictionary = state.definitions
	if not definitions.has(kind):
		definitions[kind] = Civs.definition(kind, state.civ, state.tier)
	return definitions[kind]


func available(faction: int, kind: String) -> bool:
	var spec := definition(faction, kind)
	return not spec.is_empty() and factions[faction].tier >= spec.get("tier", 1)


func defense_tower(faction: int) -> String:
	var civ: Dictionary = factions[faction].civ
	for kind in civ.get("unique_buildings", {}):
		if definition(faction, kind).get("tower", false):
			return kind
	return ""


func training_options(building: Actor) -> Array:
	var result := []
	for kind in definition(building.faction, building.kind).get("trains", []):
		if available(building.faction, kind):
			result.append(kind)
	return result


func upgrade(faction: int) -> bool:
	if not factions.has(faction):
		return false
	var state: Dictionary = factions[faction]
	var spec: Dictionary = Civs.UPGRADES.get(state.tier, {})
	var keep: Actor = actors.get(_keeps.get(faction, 0))
	if not keep or keep.hp <= 0 or state.upgrade_end != 0 or spec.is_empty() or not can_pay(faction, spec.cost):
		return false
	_spend(faction, spec.cost)
	state.upgrade_end = tick + spec.ticks
	return true


func _step_upgrades() -> void:
	for faction in factions:
		var state: Dictionary = factions[faction]
		if state.upgrade_end == 0 or tick < state.upgrade_end:
			continue
		state.upgrade_end = 0
		var keep: Actor = actors.get(_keeps.get(faction, 0))
		if not keep or keep.hp <= 0:
			continue
		state.tier += 1
		state.definitions.clear()
		for actor: Actor in actors.values():
			if actor.faction != faction or not actor.is_unit():
				continue
			actor.definition = definition(faction, actor.kind)
			var hp: int = actor.definition.hp
			actor.hp = clampi(actor.hp + hp - actor.max_hp, 0, hp)
			actor.max_hp = hp
		events.append({"type": "tier", "faction": faction, "tier": state.tier})


func _check_result() -> void:
	if _keeps.size() != 2:
		return
	var standing := _keeps.keys().filter(func(faction: int) -> bool: return actors.has(_keeps[faction]))
	if standing.size() == 1:
		match_result = standing[0]
	elif standing.is_empty():
		match_result = -2


func attack_range(actor: Actor) -> float:
	var reach: float = actor.definition.get("attack", {}).get("range", 0.0)
	var wall := wall_at(actor.cell)
	if actor.rampart and wall:
		reach *= factions[actor.faction].civ.get("defender_range", 1.0)
		if wall.definition.get("tower", false):
			reach *= 1.15
	return reach


func toggle_deploy(faction: int, ids: Array) -> void:
	for id in ids:
		var actor: Actor = actors.get(id)
		if not actor or actor.hp <= 0 or actor.faction != faction or not actor.definition.has("deploy_ticks"):
			continue
		if actor.deploy_state not in ["packed", "deployed"]:
			continue
		actor.deploy_state = "deploying" if actor.deploy_state == "packed" else "packing"
		actor.deploy_end = tick + int(actor.definition.deploy_ticks)
		actor.route.clear()
		actor.route_revision = -1


func board(faction: int, ship_id: int, ids: Array) -> void:
	Transport.board(self, faction, ship_id, ids)


func unload(faction: int, ship_id: int) -> bool:
	return Transport.unload(self, faction, ship_id)


func can_unload(ship: Actor) -> bool:
	return Transport.can_unload(self, ship)


func spawn(kind: String, faction: int, point: Vector2, facing := Vector2.DOWN) -> Actor:
	var definition := definition(faction, kind)
	if definition.is_empty():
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
	if kind == "keep" and factions[faction].playable:
		_keeps[faction] = actor.id
	if kind in ["wheat_farm", "house", "storage", "market", "shipyard"]:
		actor.tags.append("Economic")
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
	if kind != "fish_shoal":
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
	if match_result != -1:
		return
	tick += 1
	_step_upgrades()
	for controller in controllers:
		controller.step(self)
	for id in actors.keys():
		var actor: Actor = actors[id]
		if actor.hp <= 0 or actor.faction < 0 or actor.carrier != 0:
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
	_check_result()
	if match_result == -1 and not beacons.is_empty():
		_step_beacons()


func _step_unit(actor: Actor) -> void:
	if actor.deploy_state in ["deploying", "packing"]:
		if tick < actor.deploy_end:
			return
		actor.deploy_state = "deployed" if actor.deploy_state == "deploying" else "packed"
	if not actor.passengers.is_empty() and actor.unload_at > 0 and tick >= actor.unload_at:
		Transport.step_unload(self, actor)
	if actor.order == "board":
		Transport.step_board(self, actor)
	elif actor.order == "gather" or actor.order == "deliver":
		Mining.step(self, actor)
	elif actor.order == "repair":
		_repair(actor)
	elif actor.order == "build":
		_visit_build_site(actor)
	elif actor.order == "move":
		if actor.definition.get("attackWhileMoving", false):
			Combat.step(self, actor, true)
		travel(actor, actor.destination)
		if actor.position.distance_to(actor.destination) < 0.12:
			actor.order = "idle"
	elif actor.order != "stop":
		Combat.step(self, actor)


func _repair(worker: Actor) -> void:
	var target: Actor = actors.get(worker.target)
	if not target or target.hp <= 0 or target.hp >= target.max_hp:
		worker.order = "idle"
		return
	if worker.position.distance_to(target.position) > target.radius() + 1.2:
		travel(worker, target.position, target.radius() + 1.1)
		return
	var state: Dictionary = factions[worker.faction]
	if state.civ.is_empty():
		Combat.apply_effect(target, "Repairing", 10)
		return
	if tick < target.repair_at:
		return
	var amount := mini(10, target.max_hp - target.hp)
	var base_cost: Dictionary = target.definition.get("cost", {"Wood": 100})
	var factor: float = state.civ.get("repair_price", 0.70) * amount / target.max_hp
	var cost := {}
	var progress := target.repair_cost.duplicate()
	for resource in base_cost:
		var previous: float = progress.get(resource, 0.0)
		var next: float = previous + base_cost[resource] * factor
		progress[resource] = next
		cost[resource] = ceili(next - 0.000001) - ceili(previous - 0.000001)
	if can_pay(worker.faction, cost):
		_spend(worker.faction, cost)
		target.repair_cost = progress
		target.hp += amount
		target.repair_at = tick + 10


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
			grid.changed_gate(actor)
		actor.gate_open = open
	# Legacy wall layouts without civilizations use their towers as rampart positions only.
	if actor.definition.has("attack") and (not actor.is_wall() or not factions[actor.faction].civ.is_empty()
			or not factions[actor.faction].playable):
		Combat.step(self, actor, true)
	if actor.queue.is_empty():
		return
	var entry := actor.queue.front() as Dictionary
	entry.remaining = maxi(0, entry.remaining - 1)
	if entry.remaining > 0:
		return
	var naval: bool = definition(actor.faction, entry.kind).tags.has("Ship")
	var origin := actor.cell
	for cell in Grid.footprint(origin, int(actor.radius()) + 1):
		if grid.occupied.has(cell) or not grid.traversable(cell, naval):
			continue
		if _unit_at(cell):
			continue
		actor.queue.pop_front()
		var unit := spawn(entry.kind, actor.faction, Vector2(cell))
		if unit.kind == "fishing_boat":
			unit.order = "gather"
		events.append({"type": "trained", "id": unit.id, "faction": actor.faction})
		return


func _remove(actor: Actor) -> void:
	actors.erase(actor.id)
	if actor.carrier != 0:
		var carrier: Actor = actors.get(actor.carrier)
		if carrier:
			carrier.passengers.erase(actor.id)
	for passenger_id in actor.passengers:
		var passenger: Actor = actors.get(passenger_id)
		if passenger:
			passenger.hp = 0
	if not actor.is_unit() and actor.kind != "fish_shoal":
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
				result.z += int(definition(faction, entry.kind).pop)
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
	if not market or market.hp <= 0 or market.kind != "market" or market.faction != faction or not Catalog.MARKET.has(resource):
		return false
	var prices := market_prices(faction, resource)
	var debit := "Gold" if buy else resource
	var credit := resource if buy else "Gold"
	var price: int = prices.x if buy else 10
	var amount: int = 10 if buy else prices.y
	if stock(faction)[credit] + amount > storage_cap(faction) or not can_pay(faction, {debit: price}):
		return false
	_spend(faction, {debit: price})
	deposit(faction, credit, amount)
	var trades: Dictionary = factions[faction].market_trades
	var count: Vector2i = trades.get(resource, Vector2i.ZERO)
	trades[resource] = count + (Vector2i.RIGHT if buy else Vector2i.DOWN)
	return true


func market_prices(faction: int, resource: String) -> Vector2i:
	var rate: Array = Catalog.MARKET[resource]
	var spread: float = factions[faction].civ.get("market_spread", 1.0)
	var mid: float = (rate[0] + rate[1]) * 0.5
	var half: float = (rate[0] - rate[1]) * 0.5 * spread
	var count: Vector2i = factions[faction].market_trades.get(resource, Vector2i.ZERO)
	var buy := mid + half
	var sell := mid - half
	return Vector2i(floori(buy * (count.x + 1)) - floori(buy * count.x),
		ceili(sell * (count.y + 1)) - ceili(sell * count.y))


func train(building_id: int, faction: int, kind: String) -> bool:
	var building: Actor = actors.get(building_id)
	if not building or building.hp <= 0 or building.faction != faction or building.queue.size() >= MAX_QUEUE:
		return false
	if not kind in training_options(building):
		return false
	var definition := definition(faction, kind)
	var pop := population(faction)
	if pop.x + pop.z + definition.pop > pop.y or not can_pay(faction, definition.cost):
		return false
	_spend(faction, definition.cost)
	building.queue.append({"kind": kind, "remaining": definition.ticks})
	return true


func preview(faction: int, kind: String, start: Vector2i, end: Vector2i) -> Dictionary:
	var definition := definition(faction, kind)
	var tiles: Array[Dictionary] = []
	var total := {}
	var affordable := true
	if not definition.has("cost") or definition.has("speed"):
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
		var spec := definition(faction, piece)
		for resource in spec.cost:
			total[resource] = total.get(resource, 0) + spec.cost[resource]
		var reason := "Requires Castle Tier %d" % spec.get("tier", 1)
		if available(faction, piece):
			reason = placement_reason(faction, cell, piece, spec, reserved)
		if reason.is_empty() and count + index >= spec.get("limit", 999):
			reason = "Building limit reached"
		if reason.is_empty() and not can_pay(faction, total):
			reason = "Insufficient resources"
		tiles.append({"cell": cell, "kind": piece, "facing": facing, "valid": reason.is_empty(), "reason": reason})
		affordable = affordable and reason.is_empty()
		for tile in Grid.footprint(cell, spec.get("radius", 0)):
			reserved[tile] = true
	return {"tiles": tiles, "cost": total, "valid": affordable and not tiles.is_empty()}


func placement_reason(faction: int, cell: Vector2i, kind: String, definition: Dictionary,
		reserved := {}) -> String:
	var walls := Catalog.WALLS.has(kind)
	var naval := kind == "shipyard"
	var footprint := Grid.footprint(cell, definition.get("radius", 0))
	var standalone_tower: bool = not walls and definition.get("tower", false)
	for point in footprint:
		if not grid.traversable(point, naval, not naval or point == cell):
			return "Unsuitable ground"
		if grid.occupied.has(point) or reserved.has(point):
			return "Occupied tile"
		if standalone_tower and _tower_ramp.is_valid() and _tower_ramp.call(point):
			return "Ramp passage"
	var in_territory := false
	var near_army := false
	var enemy_limit := 22.0 if kind == "storage" else 18.0
	for actor: Actor in actors.values():
		if actor.faction < 0 or actor.hp <= 0 or actor.carrier != 0:
			continue
		var distance: float = actor.position.distance_to(Vector2(cell))
		if allied(faction, actor.faction):
			if actor.kind == "keep" and distance <= 38.0 or actor.definition.get("territory", false) and distance <= 24.0:
				in_territory = true
			if actor.is_unit() and actor.kind != "peasant" and distance <= (14.0 if walls or standalone_tower else 10.0):
				near_army = true
		else:
			if actor.is_unit() and Vector2i(actor.position.round()) in footprint:
				return "Occupied tile"
			if actor.kind == "keep" and distance < enemy_limit:
				return "Too close to the enemy"
		if standalone_tower and actor.kind == "keep":
			var offset: Vector2i = (actor.cell - cell).abs()
			if maxi(offset.x, offset.y) <= int(actor.radius()) + 1 + int(definition.radius):
				return "Keep spawn area"
	if not naval and kind != "storage" and not in_territory and not near_army:
		return "Too far from keep, outpost or army"
	return ""


func build(faction: int, kind: String, start: Vector2i, end: Vector2i) -> bool:
	var plan := preview(faction, kind, start, end)
	if not plan.valid:
		return false
	var blocked := {}
	for tile in plan.tiles:
		for point in Grid.footprint(tile.cell, definition(faction, tile.kind).get("radius", 0)):
			blocked[point] = true
	if not _displace_friendly_units(faction, blocked):
		return false
	_spend(faction, plan.cost)
	for tile in plan.tiles:
		spawn(tile.kind, faction, Vector2(tile.cell), tile.facing)
	return true


func _displace_friendly_units(faction: int, blocked: Dictionary) -> bool:
	var units: Array[Actor] = []
	var destinations := {}
	var footprint := blocked.duplicate()
	for actor: Actor in actors.values():
		if not actor.is_unit() or actor.hp <= 0 or actor.carrier != 0:
			continue
		var cell := Vector2i(actor.position.round())
		if footprint.has(cell) and allied(faction, actor.faction):
			units.append(actor)
		else:
			blocked[cell] = true
	for actor in units:
		var origin := Vector2i(actor.position.round())
		var candidates := Grid.footprint(origin, 4)
		candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return origin.distance_squared_to(a) < origin.distance_squared_to(b))
		for cell in candidates:
			if not blocked.has(cell) and not grid.occupied.has(cell) and grid.traversable(cell, actor.is_naval()):
				destinations[actor] = cell
				blocked[cell] = true
				break
		if not destinations.has(actor):
			return false
	for actor: Actor in destinations:
		actor.cell = destinations[actor]
		actor.position = Vector2(actor.cell)
		actor.route.clear()
		actor.route_revision = -1
		actor.rampart = false
	return true


func find_builder(faction: int, point: Vector2) -> Actor:
	var nearest: Actor
	var best_priority := 3
	var best_distance := INF
	for actor: Actor in actors.values():
		if actor.faction != faction or actor.kind != "peasant" or actor.hp <= 0 or actor.carrier != 0:
			continue
		if actor.order in ["board", "repair"]:
			continue
		var priority := 0 if actor.order in ["idle", "stop"] else (2 if actor.order == "build" else 1)
		var distance := actor.position.distance_squared_to(point)
		if priority < best_priority or (priority == best_priority and distance < best_distance):
			nearest = actor
			best_priority = priority
			best_distance = distance
	return nearest


func build_with_worker(faction: int, kind: String, start: Vector2i, end: Vector2i) -> bool:
	var site := start if Catalog.WALLS.has(kind) else end
	var worker := find_builder(faction, Vector2(site))
	if not worker:
		return false
	var first := _next_id
	if not build(faction, kind, start, end):
		return false
	if worker.order != "build":
		order_units(faction, [worker.id], "build")
	worker.build_sites.append(first)
	return true


func _visit_build_site(worker: Actor) -> void:
	var site: Actor = actors.get(worker.build_sites.front()) if not worker.build_sites.is_empty() else null
	if site and worker.position.distance_to(site.position) > site.radius() + 1.25:
		travel(worker, site.position, site.radius() + 1.15)
		return
	if not worker.build_sites.is_empty():
		worker.build_sites.pop_front()
	if worker.build_sites.is_empty():
		worker.order = "idle"


func _unit_at(cell: Vector2i) -> bool:
	for actor in actors.values():
		if actor.is_unit() and actor.hp > 0 and actor.carrier == 0 and actor.cell == cell:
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
		if actor and actor.hp > 0 and actor.carrier == 0 and actor.faction == faction and actor.is_unit():
			units.append(actor)
	var width := ceili(sqrt(float(units.size())))
	for index in units.size():
		var actor := units[index]
		actor.route.clear()
		actor.route_revision = -1
		actor.target = 0
		actor.build_sites.clear()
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
			if actor.kind == "peasant" and target and (not target.is_unit() or target.is_naval()) and allied(faction, target.faction):
				actor.target = target_id
			else:
				actor.order = "idle"
		if order == "gather" and actor.kind in ["peasant", "fishing_boat"]:
			if target and can_gather(actor, target):
				actor.source = target_id
				actor.order = "deliver" if actor.carry > 0 and actor.resource != target.resource else "gather"
			else:
				actor.source = 0
		elif order == "gather":
			actor.order = "idle"


func can_gather(actor: Actor, source: Actor) -> bool:
	return not source.resource.is_empty() and not source.is_unit() \
		and (source.kind == "fish_shoal") == actor.is_naval() \
		and (source.faction < 0 or allied(actor.faction, source.faction))


func nearest_source(actor: Actor, desired := "") -> Actor:
	var best: Actor
	var distance := INF
	for source in actors.values():
		if not can_gather(actor, source) or source.supply <= 0 and source.kind != "wheat_farm":
			continue
		if not desired.is_empty() and source.resource != desired:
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
		if storehouse.faction != actor.faction or storehouse.hp <= 0:
			continue
		if actor.is_naval() and storehouse.kind != "shipyard" or not actor.is_naval() and not storehouse.definition.get("drop_off", false):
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
		if other.faction < 0 or other.hp <= 0 or other.carrier != 0 or allied(actor.faction, other.faction):
			continue
		var candidate: float = actor.position.distance_to(other.position) - other.radius()
		if candidate <= reach and candidate < distance:
			distance = candidate
			best = other
	return best


func travel(actor: Actor, destination: Vector2, reach := 0.0) -> void:
	if not actor.is_unit() or actor.deploy_state != "packed" or actor.unload_at > 0:
		return
	var goal := Vector2i(destination.round())
	if actor.route_revision != grid.revision or actor.route_goal != goal or actor.route.is_empty() and tick >= actor.route_retry:
		actor.route = grid.path(actor, destination, reach)
		actor.route_goal = goal
		actor.route_revision = grid.revision
		actor.route_retry = tick + 8
	if actor.route.is_empty():
		return
	var speed: float = actor.definition.speed * (0.5 if (actor.effects.has("Stun") or actor.effects.has("Slow")) else 1.0)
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
		if actor.faction == faction and actor.kind == "peasant" and actor.hp > 0 and actor.carrier == 0 and actor.order in ["idle", "stop"]:
			ids.append(actor.id)
	return ids


func strike(source: Actor, target: Actor, attack: Dictionary) -> void:
	var speed: float = attack.get("projectile", 0.0)
	if speed == 0.0:
		_hit(source.faction, source.kind, target, attack)
		var cleave: float = attack.get("splash", 0.0)
		if cleave > 0.0:
			for other: Actor in actors.values():
				if other != target and other.position.distance_to(target.position) <= cleave + other.radius():
					_hit(source.faction, source.kind, other, attack)
		events.append({"type": "melee", "source": source.id, "kind": source.kind,
			"at": target.position, "direction": source.facing})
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
		"faction": source.faction, "kind": source.kind, "attack": attack, "start": source.position, "end": target.position,
		"elapsed": 0, "duration": duration}, true)
	_next_projectile += 1
	events.append({"type": "launch", "source": source.id, "kind": source.kind, "siege": attack.has("arc")})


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
					_hit(shot.faction, shot.kind, other, shot.attack)
		elif target:
			_hit(shot.faction, shot.kind, target, shot.attack)
		events.append({"type": "impact", "at": shot.end, "kind": shot.kind, "siege": splash > 0.0,
			"direction": (shot.start - shot.end).normalized()})
		shot.active = false


func _hit(faction: int, source_kind: String, target: Actor, attack: Dictionary) -> void:
	if target.hp <= 0 or target.carrier != 0 or target.faction < 0 or allied(faction, target.faction):
		return
	var damage := Combat.damage(attack, target.tags, target.rampart)
	var damage_type: String = attack.get("damage_type", "arrow" if attack.has("projectile") else "melee")
	damage = roundi(damage * target.definition.get("resistance", {}).get(damage_type, 1.0))
	target.hp = maxi(0, target.hp - damage)
	if attack.has("effect") and damage > 0:
		Combat.apply_effect(target, attack.effect, 50)
	if target.hp > 0:
		return
	var plunder: Dictionary = factions[faction].civ.get("plunder", {})
	var tags: Array = definition(faction, source_kind).get("tags", [])
	if plunder.is_empty() or not (source_kind == "viking_longboat" or "LightWarrior" in tags or "HeavyWarrior" in tags):
		return
	if target.kind in plunder.kinds or target.tags.any(func(tag: String) -> bool: return tag in plunder.tags):
		for resource in plunder.loot:
			deposit(faction, resource, plunder.loot[resource])
