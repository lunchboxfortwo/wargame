extends "res://maps/archipelago_river.gd"

const BRIDGE_HALF_SPAN := ROAD_LANDING_X
const BRIDGE_HALF_WIDTH := 2.25
const DECK_HEIGHT := 0.76


func _init() -> void:
	map_id = "twin_castles"
	map_name = "Twin Castles"


func _make_islands() -> Array[Island]:
	return [
		_main_island(Vector2(-58, -5), Vector2(47, 53), 0.40, 1.30, -ROAD_LANDING_X),
		_main_island(Vector2(58, 5), Vector2(47, 53), 2.88, 1.35, ROAD_LANDING_X),
	]


func ground_height(point: Vector2) -> float:
	var height := -INF
	for island in _islands:
		height = maxf(height, island.ground_height(point))
	if _on_bridge(point):
		height = maxf(height, DECK_HEIGHT)
	return height


func walkable(cell: Vector2i, naval: bool, placement: bool) -> bool:
	if _on_bridge(Vector2(cell)):
		return not placement and not naval and absf(float(cell.y) - _ford_z(cell.x)) < 2.0
	return super.walkable(cell, naval, placement)


func _on_bridge(point: Vector2) -> bool:
	return absf(point.x) <= BRIDGE_HALF_SPAN and absf(point.y - _ford_z(point.x)) <= BRIDGE_HALF_WIDTH


func _ford_z(_x: float) -> float:
	return 1.0


func _add_landmarks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41841
	for index in _islands.size():
		_add_path(_islands[index], -ROAD_LANDING_X if index == 0 else ROAD_LANDING_X, rng)
	for x in range(-int(BRIDGE_HALF_SPAN), int(BRIDGE_HALF_SPAN) + 1):
		var color := Color("#baaa8a").lightened(rng.randf_range(-0.06, 0.06))
		var at := Vector3(x, DECK_HEIGHT - 0.24, 1.0)
		_props.add_shape("box", at, Vector3(1.02, 0.48, 4.55), color)
		for side in [-1, 1]:
			var edge := Vector3(x, DECK_HEIGHT + 0.12, 1.0 + side * 2.16)
			_props.add_shape("box", edge, Vector3(1.01, 0.22, 0.27), color.darkened(0.12))
	for x in range(-16, 17, 4):
		for z in [-0.53, 2.53]:
			_props.add_shape("box", Vector3(x, -0.28, z), Vector3(0.88, 1.75, 0.85), Color("#827e6e"))
