extends SceneTree

const MAPS := [preload("res://maps/archipelago_river.tscn"), preload("res://maps/twin_castles.tscn")]
const Launcher := preload("res://game/launcher.gd")
const Sites := preload("res://sim/strategic_sites.gd")
const World := preload("res://sim/world.gd")
const Grid := preload("res://sim/grid.gd")
const Setup := preload("res://sim/skirmish_setup.gd")
var failures := 0


func _initialize() -> void:
	for scene in MAPS:
		var map = scene.instantiate()
		map._islands = map._make_islands()
		_check_crossing_approaches(map)
		_check_map(map)
		map.free()
	for id: String in Launcher.MAP_SCENES:
		var map = Launcher.MAP_SCENES[id].instantiate()
		map._islands = map._make_islands()
		_check_independent_lanes(map, id)
		map.free()
	if failures == 0:
		print("Terrain checks passed (farmland terraces, both crossings, resource and building access, removable boulders).")
	quit(1 if failures else 0)


func _check_independent_lanes(map, id: String) -> void:
	var lanes: Array = Sites.LANES[id]
	for z: int in lanes:
		# Block the entire midline apart from this corridor, including the main crossing.
		var world := World.new(func(cell: Vector2i, naval: bool, placement: bool) -> bool:
			return (absi(cell.x) > 2 or absi(cell.y - z) <= 4) and map.walkable(cell, naval, placement))
		world.add_faction(0)
		var start := Setup.keep_position(id, 0)
		var finish := Setup.keep_position(id, 1)
		var scout := world.spawn("spearman", 0, start)
		var path := world.grid.path(scout, finish, 0.0)
		_check(not path.is_empty(), "%s lacks an independent crossing near z=%d." % [id, z])

	if id in ["archipelago_river", "twin_castles"]:
		var world := World.new(map.walkable)
		world.add_faction(0)
		for kind in ["war_galley", "transport_ship", "fishing_boat"]:
			var ship := world.spawn(kind, 0, Vector2(0, -39))
			_check(not world.grid.path(ship, Vector2(0, 39), 0.0).is_empty(),
				"%s cannot navigate the %s channel." % [kind, id])


func _check_crossing_approaches(map) -> void:
	map._add_landmarks()
	var roads: Array[MeshInstance3D] = []
	for child in map.get_children():
		if child is MeshInstance3D:
			roads.append(child)
	var west_road := roads[0].mesh.get_aabb()
	var east_road := roads[1].mesh.get_aabb()
	_check(west_road.end.x >= -10.0 and east_road.position.x <= 10.0,
		map.map_name + " stone roads stop short of the crossing.")
	for x in [-11, 11]:
		var cell := Vector2i(x, roundi(map._ford_z(x)))
		_check(map.tower_ramp(cell), map.map_name + " lower road is open to tower placement.")
	if map.map_id != "twin_castles":
		return
	for x in [-18, 18]:
		for z in [-1, 3]:
			var cell := Vector2i(x, z)
			_check(map.walkable(cell, false, false) and map.walkable(cell, false, true),
				"Twin Castles bridge parapets blocked a dry hillside cell at %s." % cell)

	var bathymetry: Image = map._make_bathymetry().get_image()
	for island in map._islands:
		var outward := signf(island.center.y)
		var farthest: Vector2 = island.center
		for point in island.rings[1]:
			var shore := Vector2(point.x, point.z)
			if (shore.y - island.center.y) * outward > 0.0 and shore.distance_to(island.center) > farthest.distance_to(island.center):
				farthest = shore
		var halo: Vector2 = farthest + (farthest - island.center).normalized() * 12.0
		var pixel := Vector2i((halo / map.WATER_SIZE + Vector2.ONE * 0.5) * Vector2(bathymetry.get_size()))
		_check(bathymetry.get_pixelv(pixel).r < 0.90, "Twin Castles deep water cuts through the outer shoreline halo.")

		var offshore_cells := 0
		var center := Vector2i(island.center)
		for z in range(50, 61):
			for x in range(-30, 31):
				var cell := center + Vector2i(x, z * int(outward))
				if not Grid.BOUNDS.has_point(cell) or Vector2(cell).distance_squared_to(island.center) <= 3600.0:
					continue
				if map.walkable(cell, true, false) and island.shore_distance_squared(Vector2(cell)) < 16.0:
					offshore_cells += 1
					_check(map.walkable(cell, true, true), "Twin Castles rejected a near-shore shipyard tile at %s." % cell)
		_check(offshore_cells > 0, "Twin Castles regression did not cover the outer coast.")


func _check_map(map) -> void:
	var world := World.new(map.walkable)
	Setup.seed(world, map.map_id, ["teutons", "vikings"], 1)
	var workers := []
	for faction in 2:
		var island = map._islands[faction]
		var goal := Vector2(0, map._ford_z(0))

		var terrace_cells := 0
		for spoke in [10, 11, 12, 13, 14]:
			var terrace: Vector3 = island.rings[3][spoke].lerp(island.rings[4][spoke], 0.5)
			var cell := Vector2i(Vector2(terrace.x, terrace.z).round())
			if map.walkable(cell, false, true):
				terrace_cells += 1
		_check(terrace_cells >= 3, "Outer farmland terrace is too steep on " + map.map_name)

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
