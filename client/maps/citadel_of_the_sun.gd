extends "res://maps/strategic_terrain.gd"

func _init() -> void:
	map_id = "citadel_of_the_sun"
	map_name = "Citadel of the Sun"


func _ready() -> void:
	if not preview_only:
		models.colors[2] = Color("#a554b5")
	super._ready()


const FORT_SCALE := 1.4


func _shore_distance(point: Vector2) -> float:
	var local := point / MAP_SCALE
	var inland := 5.6 - Vector2(local.x * 0.53, local.y).length() * (1.5 / 37.0)
	inland += 0.5 * cos(local.x * 0.12 + local.y * 0.22)
	# End the land in a graded shoreline before the outer edge of the terrain mesh.
	var coast := (1.0 - Vector2(point.x / 104.0, point.y / 68.0).length()) * 34.0
	return minf(inland, coast)

func _hill_radius(point: Vector2) -> float:
	var at := point.abs() / FORT_SCALE
	return maxf(maxf(at.x, at.y), (at.x + at.y) / 1.53)


func _height_at(point: Vector2) -> float:
	var radius := _hill_radius(point)
	var flat := super._height_at(point)
	var terrace := 1.8 * (1.0 - smoothstep(17.0, 23.0, radius))
	terrace += 3.85 * (1.0 - smoothstep(11.0, 14.4, radius))
	var axis := minf(absf(point.x), absf(point.y)) / FORT_SCALE
	var ramp := 5.65 * (1.0 - smoothstep(10.8, 23.0, radius))
	var blend := (1.0 - smoothstep(2.4, 6.0, axis))
	var mesa := 2.5 * (1.0 - smoothstep(1.0, 7.8, ((point / MAP_SCALE).abs() - Vector2(29, 28)).length()))
	return flat + lerpf(terrace, ramp, blend) + mesa


func tower_ramp(cell: Vector2i) -> bool:
	return _hill_radius(Vector2(cell)) > 10.0 and _hill_radius(Vector2(cell)) < 21.0 		and mini(abs(cell.x), abs(cell.y)) < 4


func _terrain_color(point: Vector2, height: float, grade: float) -> Color:
	var radius := _hill_radius(point)
	if radius < 10.0:
		return Color("#d5b587").lerp(Color("#a48560"), 0.16 + sin(point.x * 0.5) * 0.12)
	if height > 3.0 or grade > 0.21:
		return Color("#c69c70").lerp(Color("#94654d"), smoothstep(0.13, 0.6, grade))
	var sand := Color("#b0a065").lerp(Color("#dbba81"), 0.53 + sin(point.x * 0.23 + point.y * 0.12) * 0.27)
	var oasis := INF
	for index in [1, 2]:
		var site: Vector2 = Sites.EXPANSIONS["citadel_of_the_sun"][index]
		oasis = minf(oasis, minf(site.distance_to(point), site.distance_to(-point)))
	return sand.lerp(Color("#8d9e5e"), 0.72 * (1.0 - smoothstep(4.0, 13.0, oasis)))


func _add_landmarks() -> void:
	for axis in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		for step in range(12, 21):
			for side in [-1, 1]:
				var across: Vector2 = Vector2(-axis.y, axis.x) * side
				var point: Vector2 = (axis * step + across * 2.7) * FORT_SCALE
				_rock(point, Vector3(0.64, 0.44, 0.73), Color("#bf9d73"), side * step)
	for point in [Vector2(-12, -10), Vector2(12, -10), Vector2(-12, 10), Vector2(12, 10)]:
		_rock(point * FORT_SCALE, Vector3(1.7, 1.22, 1.8), Color("#b18865"))
