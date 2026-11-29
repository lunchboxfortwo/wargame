extends RefCounted

const Actor := preload("actor.gd")
const BOUNDS := Rect2i(-100, -65, 201, 131)

var revision := 0
var terrain: Callable
var allies: Callable
var occupied := {}
var _grids := {}
var _land := {}
var _water := {}


func _init(surface: Callable, same_team: Callable) -> void:
	terrain = surface
	allies = same_team


func traversable(cell: Vector2i, naval := false, placement := false) -> bool:
	if not BOUNDS.has_point(cell):
		return false
	return terrain.call(cell, naval, placement)


func add(actor: Actor) -> void:
	var cells := footprint(actor.cell, int(actor.radius()))
	for cell in cells:
		occupied[cell] = actor
	_refresh_cells(cells)


func remove(actor: Actor) -> void:
	var cells := footprint(actor.cell, int(actor.radius()))
	for cell in cells:
		occupied.erase(cell)
	_refresh_cells(cells)


func changed_gate(actor: Actor = null) -> void:
	if actor:
		_refresh_cells(footprint(actor.cell, int(actor.radius())))
	else:
		revision += 1
		_grids.clear()


func _refresh_cells(cells: Array[Vector2i]) -> void:
	revision += 1
	for key: Vector2i in _grids:
		var grid: AStarGrid2D = _grids[key]
		var naval := key.y == 1
		var surface := _water if naval else _land
		for cell in cells:
			if BOUNDS.has_point(cell):
				grid.set_point_solid(cell, not surface[cell] or not _passable(cell, key.x, naval))


static func footprint(cell: Vector2i, radius: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			cells.append(cell + Vector2i(x, y))
	return cells


static func line(start: Vector2i, end: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [start]
	var current := start
	var span := (end - start).abs()
	var direction := (end - start).sign()
	var traveled := Vector2i.ZERO
	while current != end:
		if traveled.y == span.y or traveled.x < span.x and (
			(1 + 2 * traveled.x) * span.y <= (1 + 2 * traveled.y) * span.x
		):
			current.x += direction.x
			traveled.x += 1
		else:
			current.y += direction.y
			traveled.y += 1
		cells.append(current)
	return cells


func path(actor: Actor, destination: Vector2, reach: float) -> PackedVector2Array:
	var nav := _for_actor(actor)
	var start := Vector2i(actor.position.round())
	if not nav.is_in_boundsv(start):
		return PackedVector2Array()
	var goal := Vector2i(destination.round())
	var wall: Actor = occupied.get(goal)
	if not actor.is_naval() and wall and wall.is_wall() and allies.call(wall.faction, actor.faction) and reach == 0.0:
		if not wall.definition.get("gate", false):
			return _rampart_path(nav, actor, goal)
	if actor.rampart:
		return _exit_rampart(nav, actor, goal, destination, reach)
	var cells := _approach(nav, start, goal, destination, reach)
	if not cells.is_empty() and reach == 0.0 and cells[-1] == Vector2(goal):
		cells.append(destination)
	return cells


func _approach(nav: AStarGrid2D, start: Vector2i, goal: Vector2i, destination: Vector2,
		reach: float) -> PackedVector2Array:
	if not nav.is_in_boundsv(goal):
		return PackedVector2Array()
	if reach == 0.0 and not nav.is_point_solid(goal):
		var steps := nav.get_point_path(start, goal)
		return steps if start == goal else steps.slice(1)
	var nearby := footprint(goal, ceili(reach) + 1)
	nearby.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return start.distance_squared_to(a) < start.distance_squared_to(b))
	for cell in nearby:
		if not nav.is_in_boundsv(cell) or nav.is_point_solid(cell):
			continue
		if Vector2(cell).distance_to(destination) > (1.5 if reach == 0.0 else reach):
			continue
		var route := nav.get_point_path(start, cell)
		if not route.is_empty():
			return route.slice(1)
	return PackedVector2Array()


func _rampart_path(nav: AStarGrid2D, actor: Actor, goal: Vector2i) -> PackedVector2Array:
	var start := Vector2i(actor.position.round())
	if actor.rampart:
		return _on_wall(actor.faction, start, goal)
	for cell in occupied:
		var wall: Actor = occupied[cell]
		if not allies.call(wall.faction, actor.faction) or not wall.definition.get("stairs", false):
			continue
		var upper := _on_wall(actor.faction, cell, goal)
		if upper.is_empty() and cell != goal:
			continue
		var lower := nav.get_point_path(start, cell)
		if not lower.is_empty():
			var route := lower.slice(1)
			route.append_array(upper)
			return route
	return PackedVector2Array()


func _exit_rampart(nav: AStarGrid2D, actor: Actor, goal: Vector2i, destination: Vector2,
		reach: float) -> PackedVector2Array:
	for cell in occupied:
		var stair: Actor = occupied[cell]
		if not allies.call(stair.faction, actor.faction) or not stair.definition.get("stairs", false):
			continue
		var upper := _on_wall(actor.faction, actor.cell, cell)
		if upper.is_empty() and cell != actor.cell:
			continue
		var lower := _approach(nav, cell, goal, destination, reach)
		if not lower.is_empty():
			upper.append_array(lower)
			return upper
	return PackedVector2Array()


func _on_wall(faction: int, start: Vector2i, goal: Vector2i) -> PackedVector2Array:
	if start == goal:
		return PackedVector2Array()
	var parents := {start: start}
	var cells: Array[Vector2i] = [start]
	var index := 0
	while index < cells.size() and not parents.has(goal):
		var cell := cells[index]
		index += 1
		for offset in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var neighbor: Vector2i = cell + offset
			var wall: Actor = occupied.get(neighbor)
			if parents.has(neighbor) or not wall or not wall.is_wall() or not allies.call(wall.faction, faction):
				continue
			if wall.definition.get("gate", false):
				continue
			parents[neighbor] = cell
			cells.append(neighbor)
	var path := PackedVector2Array()
	if parents.has(goal):
		var cell := goal
		while cell != start:
			path.insert(0, Vector2(cell))
			cell = parents[cell]
	return path


func _for_actor(actor: Actor) -> AStarGrid2D:
	var naval := actor.is_naval()
	var key := Vector2i(actor.faction, int(naval))
	if _grids.has(key):
		return _grids[key]
	var grid := AStarGrid2D.new()
	grid.region = BOUNDS
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var surface := _water if naval else _land
	for y in range(BOUNDS.position.y, BOUNDS.end.y):
		for x in range(BOUNDS.position.x, BOUNDS.end.x):
			var cell := Vector2i(x, y)
			if not surface.has(cell):
				surface[cell] = traversable(cell, naval)
			if not surface[cell] or not _passable(cell, actor.faction, naval):
				grid.set_point_solid(cell)
	_grids[key] = grid
	return grid


func _passable(cell: Vector2i, faction: int, naval: bool) -> bool:
	var structure: Actor = occupied.get(cell)
	if not structure:
		return true
	if naval:
		return false
	if structure.definition.get("stairs", false):
		return allies.call(structure.faction, faction)
	return structure.definition.get("gate", false) and allies.call(structure.faction, faction) and not structure.definition.get("locked", false)
