extends RefCounted

const Actor := preload("../actor.gd")
const Sites := preload("../strategic_sites.gd")
const Grid := preload("../grid.gd")

const SIGNATURE := {
	"teutons": {"barracks": "swordsman", "keep": "teutonic_knight", "siege_workshop": "ironclad_ram"},
	"vikings": {"barracks": "huskarl", "shipyard": "viking_longboat"},
	"ottomans": {"shooting_range": "janissary", "siege_workshop": "great_turkish_bombard"},
	"japanese": {"barracks": "samurai", "shooting_range": "yumi_archer"},
}
const FLAGSHIPS := {
	"ottomans": ["siege_workshop", "great_turkish_bombard"],
	"teutons": ["keep", "teutonic_knight"],
}
const PRODUCTION := {
	"keep": "peasant", "barracks": "spearman", "shooting_range": "archer",
	"siege_workshop": "battering_ram", "shipyard": "war_galley",
}

var faction: int
var opponent: int
var difficulty: int
var home: Vector2
var direction: int
var next_wave: int
var waves := 0
var _built_defense_tower := false
var _lanes: Array
var _assault_waypoints := {}
var _expansions: Array[Vector2]
var _sites: Array[Vector2i] = []


func _init(team: int, enemy: int, level: int, keep_at: Vector2, toward_enemy: int, map_id := "") -> void:
	faction = team
	opponent = enemy
	difficulty = clampi(level, 0, 2)
	home = keep_at
	direction = toward_enemy
	_expansions = Sites.expansions(map_id, direction)
	_lanes = Sites.LANES.get(map_id, [])
	next_wave = [1850, 1660, 1060][difficulty] + team * 45
	_sites = Grid.footprint(Vector2i(home), 54)
	_sites.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a).distance_squared_to(home) < Vector2(b).distance_squared_to(home))


func step(world) -> void:
	if world.tick % 20 != faction % 20:
		return
	var structures := {}
	var workers: Array[Actor] = []
	var army: Array[Actor] = []
	var fleet: Array[Actor] = []
	for actor: Actor in world.actors.values():
		if actor.faction != faction or actor.hp <= 0 or actor.carrier != 0:
			continue
		if not actor.is_unit():
			if not structures.has(actor.kind):
				structures[actor.kind] = []
			structures[actor.kind].append(actor)
		elif actor.kind == "peasant":
			workers.append(actor)
		elif actor.is_naval():
			fleet.append(actor)
		else:
			army.append(actor)
	if not structures.has("keep"):
		return
	var state: Dictionary = world.factions[faction]
	var balances: Dictionary = state.stock
	_assign_workers(world, workers, structures.get("storage", []))
	for kind in ["barracks", "shooting_range"]:
		if not structures.has(kind):
			_build(world, kind)
			if world.tick < 600 and state.tier == 1 and not workers.is_empty():
				return
	if world.tick >= 550 and not structures.has("storage") and not _expansions.is_empty():
		_expand(world)
		if not structures.has("storage") and balances.Wood < 140 and balances.Metal >= 35:
			return
	if state.tier == 1 and world.tick > [620, 450, 310][difficulty] or state.tier == 2 and world.tick > [1310, 950, 780][difficulty]:
		world.upgrade(faction)

	var pop: Vector3i = world.population(faction)
	if pop.x + pop.z >= pop.y - 4 and pop.y < 60:
		_build(world, "house")
	if structures.get("wheat_farm", []).size() < 3:
		_build(world, "wheat_farm")
	if structures.has("market") and balances.Gold < (160 if state.tier < 3 else 70) and balances.Wood > 105:
		var market: Actor = structures.market.front()
		world.exchange(market.id, faction, "Wood", false)
	if state.tier > 1:
		_defense(world, structures)
	var tower_budget := _build_defense_tower(world, structures)
	if tower_budget.is_empty():
		if state.tier > 1:
			if not structures.has("siege_workshop"):
				_build(world, "siege_workshop")
			if not structures.has("market") and balances.Wood > 115:
				_build(world, "market")
		if not structures.has("shipyard") and world.actors.values().any(func(actor: Actor) -> bool: return actor.kind == "fish_shoal"):
			_build(world, "shipyard")

	var signature: Dictionary = SIGNATURE[state.civ_id]
	for kind in PRODUCTION:
		if not structures.has(kind):
			continue
		var producer: Actor = structures[kind].front()
		if not producer.queue.is_empty():
			continue
		if kind == "keep" and workers.size() < 11:
			world.train(producer.id, faction, "peasant")
			continue
		if kind == "shipyard" and fleet.size() < 2 and (fleet.is_empty() or state.tier == 1):
			world.train(producer.id, faction, "fishing_boat")
			continue
		if kind == "shipyard" and fleet.size() >= 4 or kind == "keep" and not signature.has(kind):
			continue
		var unit: String = signature.get(kind, PRODUCTION[kind])
		if kind == "barracks" and unit == "spearman" and state.tier > 1:
			unit = "swordsman"
		if not world.available(faction, unit):
			unit = PRODUCTION[kind]
		if kind == "keep" and unit == "peasant":
			continue
		var spec: Dictionary = world.definition(faction, unit)
		if not _has_training_budget(state, spec.cost, tower_budget):
			continue
		if state.tier == 3 and not _can_support_flagship(world, structures, kind, spec.cost):
			continue
		world.train(producer.id, faction, unit)

	var garrison := _garrison(world, structures, army)
	var enemy := _enemy_keep(world)
	if not enemy:
		return
	if not world.beacons.is_empty() and army.size() >= 5:
		_contest_beacons(world, army, garrison)
	if world.tick >= next_wave and army.size() >= (6 if difficulty == 0 else 5):
		waves += 1
		next_wave = world.tick + [530, 385, 280][difficulty]
		for unit in army:
			if unit.id in garrison:
				continue
			# After several waves, commit part of the heavy infantry to the Keep
			# while the rest keeps nearby defenders occupied.
			var assault := waves >= 5 and unit.tags.has("HeavyWarrior") and unit.id % 2 == 0
			if unit.tags.has("SiegeWeapon") or assault:
				var target := _objective(world, unit, enemy)
				world.order_units(faction, [unit.id], "attack", target.position, target.id)
			else:
				var approach := Vector2(direction * 18, enemy.position.y)
				var waypoint := Vector2(18 * direction, _lanes[posmod(unit.id + waves, _lanes.size())]) if not _lanes.is_empty() else approach
				if direction * unit.position.x < 0 and not world.grid.path(unit, waypoint, 0.0).is_empty():
					_assault_waypoints[unit.id] = waypoint
					world.order_units(faction, [unit.id], "attack_move", waypoint)
				else:
					var target := _objective(world, unit, enemy)
					world.order_units(faction, [unit.id], "attack", target.position, target.id)
		for ship in fleet:
			if ship.definition.has("attack"):
				_send_ship(world, ship, enemy)

	for id in _assault_waypoints.keys():
		var unit: Actor = world.actors.get(id)
		if not unit:
			_assault_waypoints.erase(id)
		elif unit.position.distance_to(_assault_waypoints[id]) < 1.5 or unit.order == "idle":
			_assault_waypoints.erase(id)
			var target := _objective(world, unit, enemy)
			world.order_units(faction, [id], "attack", target.position, target.id)

	for unit in army:
		if unit.definition.has("deploy_ticks") and unit.order == "attack":
			var target: Actor = world.actors.get(unit.target)
			if not target or target.hp <= 0:
				target = _objective(world, unit, enemy)
				world.order_units(faction, [unit.id], "attack", target.position, target.id)
			var in_range: bool = unit.position.distance_to(target.position) <= world.attack_range(unit) + target.radius()
			if in_range and unit.deploy_state == "packed" or not in_range and unit.deploy_state == "deployed":
				world.toggle_deploy(faction, [unit.id])
		elif unit.order == "attack" and not world.actors.has(unit.target):
			world.order_units(faction, [unit.id], "attack", enemy.position, enemy.id)


func _contest_beacons(world, army: Array[Actor], garrison: Array[int]) -> void:
	var objectives: Array[Dictionary] = []
	for beacon: Dictionary in world.beacons:
		if beacon.owner != faction:
			objectives.append(beacon)
	if objectives.is_empty():
		return
	var assigned := 0
	for unit in army:
		if unit.id in garrison or unit.tags.has("SiegeWeapon") or unit.order != "idle":
			continue
		var at: Vector2 = objectives[assigned % objectives.size()].position + Vector2(-direction * 2, 0)
		if unit.position.distance_to(at) > 0.5:
			world.order_units(faction, [unit.id], "attack_move", at)
		assigned += 1


func _has_training_budget(state: Dictionary, cost: Dictionary, tower_budget: Dictionary) -> bool:
	var preparing_settlement: bool = state.tier == 1 and state.upgrade_end == 0
	var reserve := {"Food": 120, "Gold": 80} if preparing_settlement else {"Food": 200, "Metal": 150, "Gold": 150}
	if state.tier == 3:
		reserve.clear()
	for resource in cost:
		if state.stock[resource] - cost[resource] < maxi(reserve.get(resource, 0), tower_budget.get(resource, 0)):
			return false
	return true


func _can_support_flagship(world, structures: Dictionary, producer: String, cost: Dictionary) -> bool:
	var civ: String = world.factions[faction].civ_id
	var flagship: Array = FLAGSHIPS.get(civ, [])
	if flagship.is_empty() or producer == flagship[0] or not structures.has(flagship[0]):
		return true
	var building: Actor = structures[flagship[0]].front()
	if not building.queue.is_empty():
		return true
	var flagship_cost: Dictionary = world.definition(faction, flagship[1]).cost
	var balances: Dictionary = world.stock(faction)
	for resource in cost:
		if balances[resource] - cost[resource] < flagship_cost.get(resource, 0):
			return false
	return true


func _assign_workers(world, workers: Array[Actor], outposts: Array) -> void:
	var assignments := ["Wood", "Gold", "Food", "Metal", "Wood", "Food", "Gold", "Metal", "Food", "Wood", "Gold"]
	var state: Dictionary = world.factions[faction]
	if state.tier == 3 and not _built_defense_tower:
		var tower: Dictionary = world.definition(faction, world.defense_tower(faction))
		if state.stock.Metal < tower.get("cost", {}).get("Metal", 0):
			assignments[0] = "Metal"
			assignments[1] = "Metal"
	var claimed := {}
	for index in workers.size():
		var worker := workers[index]
		var resource: String = assignments[index % assignments.size()]
		var best: Actor
		var score := INF
		for source: Actor in world.actors.values():
			if source.resource != resource or not world.can_gather(worker, source):
				continue
			if source.supply <= 0 and source.kind != "wheat_farm":
				continue
			var distance := home.distance_to(source.position)
			for outpost: Actor in outposts:
				distance = minf(distance, outpost.position.distance_to(source.position))
			var candidate: float = distance + claimed.get(source.id, 0) * 14.0
			if candidate < score:
				score = candidate
				best = source
		if not best:
			continue
		claimed[best.id] = claimed.get(best.id, 0) + 1
		if worker.source != best.id or worker.order in ["idle", "stop"]:
			world.order_units(faction, [worker.id], "gather", best.position, best.id)


func _expand(world) -> void:
	var spec: Dictionary = world.definition(faction, "storage")
	if not world.can_pay(faction, spec.cost):
		return
	for site in _expansions:
		var center := Vector2i(site)
		var candidates := Grid.footprint(center, 4)
		candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return center.distance_squared_to(a) < center.distance_squared_to(b))
		for cell in candidates:
			if world.build(faction, "storage", cell, cell):
				return


func _build(world, kind: String) -> bool:
	if not world.available(faction, kind) or not world.can_pay(faction, world.definition(faction, kind).cost):
		return false
	var naval := kind == "shipyard"
	for cell in _sites:
		if not naval and Vector2(cell).distance_squared_to(home) < 64.0:
			continue
		if world.grid.occupied.has(cell) or not world.grid.traversable(cell, naval, true):
			continue
		if world.build(faction, kind, cell, cell):
			return true
	return false


func _defense(world, structures: Dictionary) -> void:
	var center := Vector2i(home) + Vector2i(18 * direction, 0)
	if not structures.has("stone_wall_segment"):
		for z in [-4, 2]:
			var start := center + Vector2i(0, z)
			world.build(faction, "stone_wall_segment", start, start + Vector2i(0, 1))
	if not structures.has("stone_wall_tower") and world.available(faction, "stone_wall_tower"):
		var tower := center + Vector2i(0, 4)
		world.build(faction, "stone_wall_tower", tower, tower)
	if structures.has("stone_wall_tower") and not structures.has("stone_wall_stairs"):
		var stair := center + Vector2i(0, 5)
		world.build(faction, "stone_wall_stairs", stair, stair)


func _build_defense_tower(world, structures: Dictionary) -> Dictionary:
	if _built_defense_tower:
		return {}
	var kind: String = world.defense_tower(faction)
	if kind.is_empty() or structures.has(kind) or not world.available(faction, kind):
		return {}
	# Cover the approaches beside the wall line and leave its central passage open.
	for advance in [17, 16, 18, 15, 19, 14, 13, 12, 11, 10]:
		for flank in [7, -7, 8, -8, 6, -6, 5, -5, 9, -9]:
			var cell := Vector2i(home) + Vector2i(advance, flank) * direction
			var plan: Dictionary = world.preview(faction, kind, cell, cell)
			if plan.valid:
				_built_defense_tower = world.build(faction, kind, cell, cell)
				return {}
			if plan.tiles[0].reason == "Insufficient resources":
				return plan.cost
	return {}


func _garrison(world, structures: Dictionary, army: Array[Actor]) -> Array[int]:
	var assigned: Array[int] = []
	if not structures.has("stone_wall_tower") or not structures.has("stone_wall_stairs"):
		return assigned
	var tower: Actor = structures.stone_wall_tower.front()
	for unit in army:
		if not unit.tags.has("LightShooter") and not unit.tags.has("HeavyShooter"):
			continue
		if unit.position.distance_to(tower.position) > 12.0:
			continue
		assigned.append(unit.id)
		if unit.rampart and unit.cell == tower.cell and unit.order != "hold":
			world.order_units(faction, [unit.id], "hold")
		elif not unit.rampart and unit.order != "move":
			world.order_units(faction, [unit.id], "move", tower.position)
		if assigned.size() == 2:
			break
	return assigned


func _enemy_keep(world) -> Actor:
	for actor: Actor in world.actors.values():
		if actor.kind == "keep" and actor.faction == opponent and actor.hp > 0:
			return actor
	return null


func _objective(world, unit: Actor, keep: Actor) -> Actor:
	if not unit.tags.has("SiegeWeapon"):
		return keep
	var best := keep
	var distance := 20.0
	for defense: Actor in world.actors.values():
		if defense.faction != opponent or defense.hp <= 0:
			continue
		var candidate := keep.position.distance_to(defense.position)
		if "Tower" in defense.tags and candidate < 20.0:
			return defense
		if not defense.is_wall():
			continue
		if candidate < distance:
			best = defense
			distance = candidate
	return best


func _send_ship(world, ship: Actor, keep: Actor) -> void:
	var target: Actor
	var distance := INF
	for actor: Actor in world.actors.values():
		if actor.faction != opponent or not actor.is_naval() and actor.kind != "shipyard":
			continue
		var candidate := ship.position.distance_squared_to(actor.position)
		if candidate < distance:
			target = actor
			distance = candidate
	if target:
		world.order_units(faction, [ship.id], "attack", target.position, target.id)
		return
	# Patrol the enemy coast when there is no hostile fleet to intercept.
	var shore := Vector2i(15 * -direction, 10 if keep.position.y > 0 else -10)
	for cell in Grid.footprint(shore, 6):
		if world.grid.traversable(cell, true) and not world.grid.occupied.has(cell):
			world.order_units(faction, [ship.id], "attack_move", Vector2(cell))
			return
