extends SceneTree

const Launcher := preload("res://game/launcher.gd")
const Actor := preload("res://sim/actor.gd")
const Grid := preload("res://sim/grid.gd")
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
		var home := Setup.keep_position(id, 0)
		var enemy := Setup.keep_position(id, 1)
		_check(home.distance_to(enemy) >= 110.0, id + " Keeps are too close.")
		for faction in 2:
			_build_base(world, id, faction)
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
	var nodes := [{}, {}]
	for actor: Actor in world.actors.values():
		if actor.faction >= 0 or actor.supply != (1000 if actor.resource == "Wood" else 1800):
			continue
		if actor.resource not in ["Wood", "Gold", "Metal"] or absf(actor.position.x) > 45.0:
			continue
		var bank: Dictionary = nodes[0 if actor.position.x < 0 else 1]
		bank[actor.resource] = bank.get(actor.resource, 0) + 1
		for faction in 2:
			var worker := _find(world, "peasant", faction)
			var route := world.grid.path(worker, actor.position, actor.radius() + 1.0)
			_check(not route.is_empty(), "%s has an unreachable expansion at %s." % [id, actor.position])
	for bank in nodes:
		_check(bank == {"Gold": 1, "Metal": 1, "Wood": 2}, id + " is missing expansion resources on one bank.")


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
