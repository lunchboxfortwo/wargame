extends Node3D

const Island := preload("res://maps/island.gd")
const Props := preload("res://maps/diorama_props.gd")
const Match := preload("res://game/skirmish.gd")
const Models := preload("res://rendering/models.gd")
const WATER := preload("res://maps/shoreline.gdshader")
const Grid := preload("res://sim/grid.gd")
const MAP_SCALE := Vector2(1.7, 1.65)
const WATER_SIZE := 720.0
const BATHYMETRY_RESOLUTION := 512
const MAX_GRADE := 0.95
const ROAD_LANDINGS := Vector2(-6.0, 9.0)
const ROAD_INLAND_FRACTION := 0.20
const SLOPE_SAMPLES := [
	Vector2(0.55, 0), Vector2(-0.55, 0), Vector2(0, 0.55), Vector2(0, -0.55),
	Vector2(0.39, 0.39), Vector2(-0.39, 0.39), Vector2(0.39, -0.39), Vector2(-0.39, -0.39),
]

var _islands: Array[Island] = []
var _props := Props.new()
var _blocked_slopes := {}
var models := Models.new()
var skirmish: Match
var map_id := "archipelago_river"
var map_name := "Archipelago River"
var match_settings := {}
var preview_only := false

@onready var _camera := $DioramaCamera

func _ready() -> void:
	_add_lighting()
	_add_terrain()
	_add_water()
	_add_landmarks()
	_props.add_to(self)
	if preview_only:
		_camera.show_overview()
		return
	skirmish = Match.new()
	skirmish.settings = match_settings
	skirmish.map = self
	skirmish.camera = _camera
	add_child(skirmish)


func ground_height(point: Vector2) -> float:
	var height := _island_height(point)
	if height < 0.15 and _on_shoal(point):
		return 0.16
	return height


func _shoal_distance(point: Vector2) -> float:
	var center := _ford_z(point.x)
	return minf(absf(point.y - center), minf(absf(point.y + 22.0), absf(point.y - 23.0)))


func _on_shoal(point: Vector2) -> bool:
	return absf(point.x) <= 37.0 and _shoal_distance(point) <= 2.65


func _island_height(point: Vector2) -> float:
	var height := -INF
	for island in _islands:
		height = maxf(height, island.ground_height(point))
	return height


func _road_landing_x(index: int) -> float:
	return ROAD_LANDINGS[index]


func walkable(cell: Vector2i, naval: bool, placement: bool) -> bool:
	var point := Vector2(cell)
	var height := ground_height(point)
	if naval:
		return (height < 0.15 or not placement and _on_shoal(point) and _island_height(point) < 0.15) \
			and (not placement or _near_shore(point))
	if not placement and _on_shoal(point):
		return true
	if height <= (0.65 if placement else 0.15):
		return false
	if not _blocked_slopes.has(cell):
		_blocked_slopes[cell] = _too_steep(point, height)
	return not _blocked_slopes[cell]


func tower_ramp(cell: Vector2i) -> bool:
	for index in 2:
		var island := _islands[index]
		var x := _road_landing_x(index)
		var landing := Vector2(x, _ford_z(x))
		var approach := island.center.lerp(landing, ROAD_INLAND_FRACTION)
		var nearest := Geometry2D.get_closest_point_to_segment(Vector2(cell), landing, approach)
		if nearest.distance_squared_to(Vector2(cell)) <= 1.25 * 1.25:
			return true
	return false


func _too_steep(point: Vector2, height: float) -> bool:
	for offset: Vector2 in SLOPE_SAMPLES:
		var neighbor := maxf(0.15, ground_height(point + offset))
		if absf(neighbor - height) > MAX_GRADE * offset.length():
			return true
	return false


func _near_shore(point: Vector2) -> bool:
	for island in _islands:
		if island.is_near_coast(point, 4.0) and island.shore_distance_squared(point) < 16.0:
			return true
	return false


func ground_position(point: Vector2, naval := false) -> Vector3:
	return Vector3(point.x, 0.11 if naval else maxf(0.15, ground_height(point)), point.y)


func make_actor_model(kind: String, faction: int) -> Node3D:
	return models.make(kind, faction)


func pick_ground(screen: Vector2) -> Vector2:
	var origin: Vector3 = _camera.project_ray_origin(screen)
	var ray: Vector3 = _camera.project_ray_normal(screen)
	var upper := 8.0
	var lower := 0.10
	for _iteration in 14:
		var height := (upper + lower) * 0.5
		var along := origin + ray * ((height - origin.y) / ray.y)
		if height > ground_height(Vector2(along.x, along.z)):
			upper = height
		else:
			lower = height
	var result := origin + ray * (((upper + lower) * 0.5 - origin.y) / ray.y)
	return Vector2(result.x, result.z)


func _ford_z(x: float) -> float:
	var local_x := x / MAP_SCALE.x
	return MAP_SCALE.y * (1.3 + local_x * 0.18 + sin(local_x * 0.32) * 1.2)

func _add_lighting() -> void:
	var environment := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#73b5ec")
	sky_material.sky_horizon_color = Color("#d7ebec")
	sky_material.ground_horizon_color = Color("#cadbd4")
	sky_material.ground_bottom_color = Color("#4a5d4e")
	sky_material.sun_angle_max = 16.0
	sky.sky_material = sky_material
	environment.sky = sky
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#b6daff")
	environment.ambient_light_sky_contribution = 0.20
	environment.ambient_light_energy = 0.43
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_white = 2.0
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46.0, -39.0, 0.0)
	sun.light_color = Color("#fff3d6")
	sun.light_energy = 1.32
	sun.light_angular_distance = 1.3
	sun.shadow_enabled = true
	sun.shadow_bias = 0.10
	sun.shadow_normal_bias = 1.1
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 400.0
	sun.directional_shadow_split_1 = 0.58
	add_child(sun)

func _make_islands() -> Array[Island]:
	return [
		_main_island(Vector2(-57, -8), Vector2(43, 40), 0.12, 1.0, _road_landing_x(0)),
		_main_island(Vector2(57, 9), Vector2(43, 39), 2.9, 1.18, _road_landing_x(1)),
		Island.new(Vector2(0, -22), Vector2(7, 4), 0.8, 0.34),
		Island.new(Vector2(3, 23), Vector2(9, 5), 2.1, 0.38),
		Island.new(Vector2(-7, -48), Vector2(9, 6), 2.0, 0.32),
		Island.new(Vector2(19, 50), Vector2(10, 7), 5.2, 0.39),
		Island.new(Vector2(-92, 39), Vector2(8, 6), 3.2, 0.33),
		Island.new(Vector2(88, -38), Vector2(7, 9), 1.2, 0.36),
	]


func _main_island(center: Vector2, radii: Vector2, phase: float, elevation: float, crossing_x: float) -> Island:
	var road := Vector2(crossing_x, _ford_z(crossing_x)) - center
	return Island.new(center, radii, phase, elevation, road.normalized(), road)


func _add_terrain() -> void:
	_islands = _make_islands()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for island in _islands:
		island.add_to(surface)
	var terrain := MeshInstance3D.new()
	terrain.name = "TerracedTerrain"
	terrain.mesh = surface.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.91
	terrain.material_override = material
	add_child(terrain)

func _add_water() -> void:
	var water := MeshInstance3D.new()
	water.name = "River"
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * WATER_SIZE
	water.mesh = plane
	water.position.y = 0.05
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = WATER
	material.set_shader_parameter("map_size", WATER_SIZE)
	material.set_shader_parameter("bathymetry", _make_bathymetry())
	water.material_override = material
	add_child(water)

func _make_bathymetry() -> ImageTexture:
	# Red stores the shoreline distance. Green stores the stylized water depth.
	const RESOLUTION := BATHYMETRY_RESOLUTION
	var image := Image.create_empty(RESOLUTION, RESOLUTION, false, Image.FORMAT_RG8)
	for y in RESOLUTION:
		var z := ((float(y) + 0.5) / RESOLUTION - 0.5) * WATER_SIZE
		for x in RESOLUTION:
			var point := Vector2(((float(x) + 0.5) / RESOLUTION - 0.5) * WATER_SIZE, z)
			var nearest := 256.0
			for island in _islands:
				if island.is_near_coast(point, 16.0):
					nearest = minf(nearest, island.shore_distance_squared(point))
			var shore := sqrt(nearest)
			var ford := smoothstep(2.65, 7.3, _shoal_distance(point))
			var ford_edge := smoothstep(29.0, 39.0, absf(point.x))
			var depth := minf(shore * 1.30, lerpf(1.15, 16.0, maxf(ford, ford_edge)))
			image.set_pixel(x, y, Color(shore / 16.0, depth / 16.0, 0.0))
	return ImageTexture.create_from_image(image)

func _add_landmarks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21417
	for index in 2:
		_add_path(_islands[index], _road_landing_x(index), rng)


func _add_path(island: Island, crossing_x: float, rng: RandomNumberGenerator) -> void:
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLES)
	var previous := PackedVector3Array()
	var crossing := Vector2(crossing_x, _ford_z(crossing_x))
	var axis := (crossing - island.center).normalized()
	var across := Vector2(-axis.y, axis.x)
	for index in 128:
		var fraction := float(index) / 127.0
		var center := island.center.lerp(crossing, lerpf(ROAD_INLAND_FRACTION, 1.0, fraction))
		var cross_section := PackedVector3Array()
		for side in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			var point: Vector2 = center + across * side * (0.90 + 0.12 * cos(fraction * 46.0))
			var height := ground_height(point)
			if height == -INF or height < 0.14:
				break
			cross_section.append(Vector3(point.x, height + 0.074, point.y))
		if cross_section.size() != 5:
			break
		if index > 0:
			for lane in 4:
				var color := Color("#b7ab89").lightened(rng.randf_range(-0.045, 0.05))
				var cells := [previous[lane], cross_section[lane], previous[lane + 1],
					cross_section[lane], cross_section[lane + 1], previous[lane + 1]]
				for vertex in cells:
					strip.set_color(color)
					strip.set_normal(Vector3.UP)
					strip.add_vertex(vertex)
		previous = cross_section
	var path := MeshInstance3D.new()
	path.name = "StoneRoad"
	path.mesh = strip.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.88
	path.material_override = material
	path.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(path)
