extends SceneTree

const MAPS := [preload("res://maps/archipelago_river.tscn"), preload("res://maps/twin_castles.tscn")]
const World := preload("res://sim/world.gd")
const Grid := preload("res://sim/grid.gd")
const Setup := preload("res://sim/skirmish_setup.gd")
var failures := 0


func _initialize() -> void:
	for scene in MAPS:
		var map = scene.instantiate()
		map._islands = map._make_islands()
		_check_map(map)
		map.free()
	if failures == 0:
		print("Terrain checks passed (cliffs, both ramps, resource and building access, removable boulders).")
	quit(1 if failures else 0)


func _check_map(map) -> void:
	var world := World.new(map.walkable)
	Setup.seed(world, map.map_id, ["teutons", "vikings"], 1)
	var workers := []
	for faction in 2:
		var island = map._islands[faction]
		var outward := -1.0 if faction == 0 else 1.0
		var crossing_x := 12.0 * outward
		var crossing := Vector2(crossing_x, map._ford_z(crossing_x))
		var goal := Vector2(0, map._ford_z(0))
		var road: Vector2 = island.center.direction_to(crossing)

		var steep_cells := []
		for spoke in [10, 11, 12, 13, 14]:
			var cliff: Vector3 = island.rings[5][spoke].lerp(island.rings[6][spoke], 0.5)
			var cell := Vector2i(Vector2(cliff.x, cliff.z).round())
			if map.ground_height(Vector2(cell)) > 0.65 and not map.walkable(cell, false, false):
				steep_cells.append(cell)
		_check(steep_cells.size() >= 3, "Cliff ring contains walkable tiles on " + map.map_name)
		for cell in steep_cells:
			_check(not map.walkable(cell, false, true), "Cliff permitted construction.")

		var worker = world.actors.values().filter(func(actor): return actor.faction == faction and actor.kind == "peasant").front()
		workers.append(worker)
		var route := world.grid.path(worker, goal.round(), 0.0)
		_check(not route.is_empty() and route[-1].is_equal_approx(goal.round()),
			"%s faction %d could not reach the crossing from its base." % [map.map_name, faction])
		var on_grade := false
		for at in route:
			_check(map.walkable(Vector2i(at.round()), false, false), "Path crossed a blocked cliff or bridge edge.")
			var height: float = map.ground_height(at) / island.height_scale
			if height > 2.15 and height < 3.9:
				on_grade = true
				_check(absf((at - island.center).cross(road)) < 5.5, "Path descended away from a graded ramp.")
		_check(on_grade, "Path never descended the plateau's graded ramp.")

	for actor in world.actors.values():
		if actor.is_naval() or actor.kind == "fish_shoal":
			continue
		for point in Grid.footprint(actor.cell, 0 if actor.is_unit() else int(actor.radius())):
			_check(map.walkable(point, false, not actor.is_unit()),
				"%s began on unsuitable ground at %s on %s." % [actor.kind, point, map.map_name])
		if actor.resource.is_empty():
			continue
		var worker = workers[0 if actor.position.x < 0 else 1]
		var reach: float = actor.radius() + (1.07 if actor.kind == "wheat_farm" else 0.7)
		_check(worker.position.distance_to(actor.position) <= reach
			or not world.grid.path(worker, actor.position, reach).is_empty(), "%s has no approach from the base." % actor.kind)

	var worker = workers[0]
	var mine_tile := Vector2i.MAX
	for cell in Grid.footprint(worker.cell, 7):
		if map.walkable(cell, false, true) and not world.grid.occupied.has(cell) and not world._unit_at(cell):
			if not world.grid.path(worker, Vector2(cell), 0.0).is_empty():
				mine_tile = cell
				break
	_check(mine_tile != Vector2i.MAX, "Cannot arrange a rock on a reachable plateau.")
	if mine_tile == Vector2i.MAX:
		return
	var ore := world.add_source("metal_ore", Vector2(mine_tile), "Metal", 50)
	var detour := world.grid.path(worker, ore.position, 0.0)
	_check(not detour.has(Vector2(mine_tile)) and not world.grid._passable(mine_tile, 0, false),
		"Ground path entered a boulder.")
	var plan := world.preview(0, "wooden_wall_segment", mine_tile, mine_tile)
	_check(not plan.valid and plan.tiles[0].reason == "Occupied tile", "Construction overlapped a boulder.")
	ore.supply = 0
	world.step()
	_check(world.grid.path(worker, Vector2(mine_tile), 0.0).has(Vector2(mine_tile)), "Mined rock still blocked pathing.")


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
