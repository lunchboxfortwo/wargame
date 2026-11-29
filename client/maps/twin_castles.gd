extends "res://maps/archipelago_river.gd"

const BRIDGE_HALF_WIDTH := 2.25
const DECK_HEIGHT := 0.76
const BRIDGE_LANDINGS := Vector2(-4.0, 8.0)


func _init() -> void:
	map_id = "twin_castles"
	map_name = "Twin Castles"


func _make_islands() -> Array[Island]:
	return [
		_main_island(Vector2(-58, -5), Vector2(47, 53), 0.40, 1.30, _road_landing_x(0)),
		_main_island(Vector2(58, 5), Vector2(47, 53), 2.88, 1.35, _road_landing_x(1)),
	]


func _road_landing_x(index: int) -> float:
	return BRIDGE_LANDINGS[index]


func ground_height(point: Vector2) -> float:
	var height := super.ground_height(point)
	if _on_bridge(point):
		height = maxf(height, DECK_HEIGHT)
	return height


func walkable(cell: Vector2i, naval: bool, placement: bool) -> bool:
	if _on_bridge(Vector2(cell)) and _island_height(Vector2(cell)) < DECK_HEIGHT:
		return not placement and (naval and _island_height(Vector2(cell)) < 0.15 \
			or not naval and absf(float(cell.y) - _ford_z(cell.x)) < 2.0)
	return super.walkable(cell, naval, placement)


func _shoal_distance(point: Vector2) -> float:
	return minf(absf(point.y + 25.0), absf(point.y - 25.0))


func _on_bridge(point: Vector2) -> bool:
	return point.x >= BRIDGE_LANDINGS.x - 0.5 and point.x <= BRIDGE_LANDINGS.y + 0.5 \
		and absf(point.y - _ford_z(point.x)) <= BRIDGE_HALF_WIDTH


func _ford_z(_x: float) -> float:
	return 1.0


func _add_landmarks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41841
	for index in _islands.size():
		_add_path(_islands[index], _road_landing_x(index), rng)
	for x in range(int(BRIDGE_LANDINGS.x), int(BRIDGE_LANDINGS.y) + 1):
		var color := Color("#baaa8a").lightened(rng.randf_range(-0.06, 0.06))
		var at := Vector3(x, DECK_HEIGHT - 0.24, 1.0)
		_props.add_shape("box", at, Vector3(1.02, 0.48, 4.55), color)
		for side in [-1, 1]:
			var edge := Vector3(x, DECK_HEIGHT + 0.12, 1.0 + side * 2.16)
			_props.add_shape("box", edge, Vector3(1.01, 0.22, 0.27), color.darkened(0.12))
	for x in range(int(BRIDGE_LANDINGS.x) + 2, int(BRIDGE_LANDINGS.y), 4):
		for z in [-0.53, 2.53]:
			if _island_height(Vector2(x, z)) >= DECK_HEIGHT:
				continue
			_props.add_shape("box", Vector3(x, -0.28, z), Vector3(0.88, 1.75, 0.85), Color("#827e6e"))
