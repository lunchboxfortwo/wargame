extends SceneTree

const Launcher := preload("res://game/launcher.gd")
const Catalog := preload("res://data/roster.gd")
const Civs := preload("res://data/civilizations.gd")
const Actor := preload("res://sim/actor.gd")
const Grid := preload("res://sim/grid.gd")
const Sites := preload("res://sim/strategic_sites.gd")
const Setup := preload("res://sim/skirmish_setup.gd")
const World := preload("res://sim/world.gd")
const PERIMETER := 16
const BUILDINGS := {
	"wheat_farm": 4, "house": 8, "barracks": 1, "shooting_range": 1, "stable": 1,
	"siege_workshop": 1, "market": 1, "storage": 1,
}

var failures := 0


func _initialize() -> void:
	for id: String in Launcher.MAP_SCENES:
		var map = Launcher.MAP_SCENES[id].instantiate()
		map._islands = map._make_islands()
		var world := World.new(map.walkable, map.tower_ramp)
		Setup.seed(world, id, ["teutons", "vikings"], 1)
		_check_expansions(world, id)
		_check_walls_and_towers(map, id)
		var home := Setup.keep_position(id, 0)
		var enemy := Setup.keep_position(id, 1)
		_check(home.distance_to(enemy) >= 110.0, id + " Keeps are too close.")
		for faction in 2:
			_build_base(world, id, faction)
			_check_coast_and_outpost(world, id, faction)
		for faction in 2:
			var worker := _find(world, "peasant", faction)
			var other_home := Vector2i(Setup.keep_position(id, 1 - faction))
			var gate_cell := other_home + Vector2i(PERIMETER if faction == 1 else -PERIMETER, 0)
			var gate: Actor = world.grid.occupied.get(gate_cell)
			var approach := world.grid.path(worker, Vector2(gate_cell), 1.0)
			_check(not approach.is_empty(), "%s faction %d could not reach the opposing gate." % [id, faction])
			if gate != null and gate.definition.get("gate", false):
				world._remove(gate)
			var opposing_keep := _find(world, "keep", 1 - faction)
			var route := world.grid.path(worker, opposing_keep.position, opposing_keep.radius() + 1.0)
			_check(not route.is_empty(), "%s faction %d could not reach the opposing Keep after breaching the gate." % [id, faction])
		map.free()
	if failures == 0:
		print("Full base construction and Keep routes passed on all maps.")
	quit(1 if failures else 0)


func _check_expansions(world: World, id: String) -> void:
	for faction in 2:
		var home := Setup.keep_position(id, faction)
		var worker := _find(world, "peasant", faction)
		var home_supply := 0
		for actor: Actor in world.actors.values():
			if actor.faction < 0 and actor.resource in ["Wood", "Gold", "Metal"] and actor.position.distance_to(home) <= 16:
				home_supply += actor.supply
		_check(home_supply > 0 and home_supply <= 1800, id + " has an oversized starter economy.")
		for center in Sites.expansions(id, 1 if faction == 0 else -1):
			var supply := 0
			var resources := {}
			for actor: Actor in world.actors.values():
				if actor.supply < 1600 or actor.resource not in ["Wood", "Gold", "Metal"] or actor.position.distance_to(center) > 11:
					continue
				supply += actor.supply
				resources[actor.resource] = true
				var route := world.grid.path(worker, actor.position, actor.radius() + 1.0)
				_check(not route.is_empty(), "%s has an unreachable expansion at %s." % [id, actor.position])
			_check(resources.size() == 3 and supply > home_supply, "%s lacks rich deposits around %s." % [id, center])


func _check_coast_and_outpost(world: World, id: String, faction: int) -> void:
	var home := Setup.keep_position(id, faction)
	var shipyard := false
	for z in range(Grid.BOUNDS.position.y, Grid.BOUNDS.end.y):
		for x in range(Grid.BOUNDS.position.x, Grid.BOUNDS.end.x):
			var cell := Vector2i(x, z)
			if Vector2(cell).distance_to(home) <= 25 or not world.grid.traversable(cell, true, true):
				continue
			if world.build(faction, "shipyard", cell, cell):
				shipyard = true
				break
		if shipyard:
			break
	_check(shipyard, id + " has no buildable coast outside the former Keep leash.")
	var direction := 1 if faction == 0 else -1
	var anchor := Vector2i(8 * -direction, 0)
	for center in Sites.expansions(id, direction):
		if center.distance_to(home) > 38:
			anchor = Vector2i(center)
			break
	for cell in Grid.footprint(anchor, 10):
		if Vector2(cell).distance_to(home) <= 38 or not world.build(faction, "storage", cell, cell):
			continue
		for nearby in Grid.footprint(cell, 8):
			if Vector2(nearby).distance_to(home) <= 38 or not world.preview(faction, "house", nearby, nearby).valid:
				continue
			var worker := world.spawn("peasant", faction, Vector2(nearby))
			_check(world.build(faction, "house", nearby, nearby) and not world.grid.occupied.has(Vector2i(worker.position.round())),
				id + " blocked construction on a friendly worker at an expansion.")
			return
	_check(false, id + " could not anchor expansion territory past the Keep radius.")


func _check_walls_and_towers(map, id: String) -> void:
	for civ: String in Civs.IDS:
		var world := World.new(map.walkable, map.tower_ramp)
		var home := Vector2i(Setup.keep_position(id, 0))
		world.add_faction(0, {"Wood": 1000, "Gold": 1000, "Metal": 1000}, civ)
		world.factions[0].tier = 3
		world.spawn("keep", 0, Vector2(home))
		var kinds := Catalog.WALLS.keys()
		kinds.append(world.defense_tower(0))
		for kind: String in kinds:
			if not world.available(0, kind):
				continue
			var placed := false
			for cell in Grid.footprint(home, 12):
				if world.build(0, kind, cell, cell):
					placed = true
					break
			_check(placed, "%s could not place %s as %s." % [id, kind, civ])


func _build_base(world: World, id: String, faction: int) -> void:
	var home := Vector2i(Setup.keep_position(id, faction))
	world.factions[faction].tier = 3
	for resource: String in world.stock(faction):
		world.stock(faction)[resource] = 10000

	var counts := BUILDINGS.duplicate()
	counts[world.defense_tower(faction)] = 3
	var sites := Grid.footprint(home, PERIMETER - 3)
	sites.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(home) < b.distance_squared_to(home))
	for kind: String in counts:
		var remaining: int = counts[kind]
		for actor: Actor in world.actors.values():
			if actor.faction == faction and actor.kind == kind:
				remaining -= 1
		for site in sites:
			if remaining == 0:
				break
			# Keep a central lane to the gates and leave room around the Keep.
			if absi(site.y - home.y) < 4 or site.distance_squared_to(home) < 36:
				continue
			if world.build(faction, kind, site, site):
				remaining -= 1
		_check(remaining == 0, "%s faction %d ran out of room for %s." % [id, faction, kind])

	for side in [-1, 1]:
		var front := home + Vector2i(PERIMETER * side, 0)
		for span in [Vector2i(-PERIMETER, -1), Vector2i(1, PERIMETER)]:
			_wall(world, id, faction, front + Vector2i(0, span.x), front + Vector2i(0, span.y))
		_check(world.build(faction, "wooden_wall_gate", front, front), "%s could not place a gate." % id)
		var edge := home + Vector2i(0, PERIMETER * side)
		_wall(world, id, faction, edge + Vector2i(1 - PERIMETER, 0), edge + Vector2i(PERIMETER - 1, 0))


func _wall(world: World, id: String, faction: int, first: Vector2i, last: Vector2i) -> void:
	_check(world.build(faction, "wooden_wall_segment", first, last),
		"%s faction %d could not build the wall from %s to %s." % [id, faction, first, last])


func _find(world: World, kind: String, faction: int) -> Actor:
	for actor: Actor in world.actors.values():
		if actor.kind == kind and actor.faction == faction:
			return actor
	return null


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
