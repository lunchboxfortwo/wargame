extends RefCounted

const STEPS := 48
const SCALES := [1.13, 1.0, 0.92, 0.87, 0.82, 0.77, 0.68, 0.61, 0.37, 0.15]
const HEIGHTS := [-2.8, 0.05, 0.68, 1.22, 1.85, 2.38, 4.30, 4.70, 4.82, 4.82]
const BANDS := [
	Color("#b5ad75"), Color("#e4ce9b"), Color("#aeb583"), Color("#729951"),
	Color("#63894c"), Color("#858976"), Color("#a3a691"), Color("#5d914e"),
	Color("#508744"), Color("#508744")
]

var center: Vector2
var rings: Array[PackedVector3Array] = []
var height_scale: float
var phase: float
var _radii: Vector2
var _shore_radius := 0.0

func _init(origin: Vector2, radii: Vector2, shape_phase: float, elevation: float,
		peninsula: Vector2 = Vector2.ZERO, road_direction := Vector2.ZERO) -> void:
	center = origin
	_radii = radii
	height_scale = elevation
	phase = shape_phase
	# Directions are evaluated in the island's elliptical coordinates.
	var road_axis := (road_direction / radii).normalized()
	for ring in SCALES.size():
		var points := PackedVector3Array()
		for step in STEPS:
			var angle := TAU * float(step) / STEPS
			var direction := Vector2(cos(angle), sin(angle))
			var silhouette := 1.0 + 0.103 * sin(3.0 * angle + phase)
			silhouette += 0.060 * cos(5.0 * angle - phase) + 0.035 * sin(9.0 * angle + phase)
			silhouette += 0.065 * pow(maxf(0.0, direction.dot(peninsula)), 12.0)
			var inset: float = SCALES[ring]
			var terrace := 0.034 * cos(angle * 4.0 + phase + inset * 5.0) * sin(inset * PI)
			var point := center + direction * radii * (inset * silhouette + terrace)
			if ring == 1:
				_shore_radius = maxf(_shore_radius, center.distance_to(point))
			var y: float = HEIGHTS[ring] * height_scale
			if ring > 1 and ring < 8:
				y += sin(7.0 * angle + phase) * 0.17 * height_scale
			if not road_axis.is_zero_approx() and ring >= 2 and ring <= 7:
				var blend := smoothstep(0.86, 0.98, direction.dot(road_axis))
				var grade := clampf(inverse_lerp(1.0, 0.61, inset), 0.0, 1.0)
				y = lerpf(y, lerpf(0.05, 4.82, grade) * height_scale, blend)
			points.append(Vector3(point.x, y, point.y))
		rings.append(points)

func add_to(surface: SurfaceTool) -> void:
	for ring in rings.size() - 1:
		for step in STEPS:
			var next := (step + 1) % STEPS
			var a := rings[ring][step]
			var b := rings[ring][next]
			var c := rings[ring + 1][step]
			var d := rings[ring + 1][next]
			_triangle(surface, a, b, c, ring, step, 0.0)
			_triangle(surface, b, d, c, ring, step, 0.027)
	var top := Vector3(center.x, HEIGHTS.back() * height_scale, center.y)
	for step in STEPS:
		_triangle(surface, rings.back()[step], rings.back()[(step + 1) % STEPS], top,
			rings.size() - 1, step, 0.04)

func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		band: int, step: int, variation: float) -> void:
	var normal := (c - a).cross(b - a).normalized()
	var base: Color = BANDS[band]
	var tone := sin(float(step) * 2.37 + float(band) * 5.97 + phase) * 0.028
	var color := base.lightened(tone + variation - 0.025)
	for vertex in [a, b, c]:
		surface.set_color(color)
		surface.set_normal(normal)
		surface.add_vertex(vertex)

func is_near_coast(point: Vector2, offshore_distance: float) -> bool:
	var radius := _shore_radius + offshore_distance
	return point.distance_squared_to(center) <= radius * radius


func shore_distance_squared(point: Vector2) -> float:
	var waterline := rings[1]
	var nearest := INF
	for index in STEPS:
		var a := Vector2(waterline[index].x, waterline[index].z)
		var next := waterline[(index + 1) % STEPS]
		var b := Vector2(next.x, next.z)
		var nearest_point := Geometry2D.get_closest_point_to_segment(point, a, b)
		nearest = minf(nearest, point.distance_squared_to(nearest_point))
	return nearest

func ground_height(point: Vector2) -> float:
	var offset := (point - center) / _radii
	if offset.length_squared() > 1.85:
		return -INF
	# All rings use the same radial spokes, even where terraces change height.
	var step := mini(STEPS - 1, floori(fposmod(offset.angle(), TAU) * STEPS / TAU))
	var next := (step + 1) % STEPS
	for ring in range(rings.size() - 1, -1, -1):
		var a := rings[ring][step]
		var b := rings[ring][next]
		var height: float
		if ring == rings.size() - 1:
			var top := Vector3(center.x, HEIGHTS.back() * height_scale, center.y)
			height = _triangle_height(point, a, b, top)
		else:
			var c := rings[ring + 1][step]
			var d := rings[ring + 1][next]
			height = _triangle_height(point, a, b, c)
			if height == -INF:
				height = _triangle_height(point, b, d, c)
		if height != -INF:
			return height
	return -INF

func _triangle_height(point: Vector2, a: Vector3, b: Vector3, c: Vector3) -> float:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var ac := Vector2(c.x - a.x, c.z - a.z)
	var offset := point - Vector2(a.x, a.z)
	var area := ab.cross(ac)
	var u := offset.cross(ac) / area
	var v := ab.cross(offset) / area
	if u < -0.0001 or v < -0.0001 or u + v > 1.0001:
		return -INF
	return a.y + (b.y - a.y) * u + (c.y - a.y) * v
