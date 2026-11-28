extends Node3D

const Island := preload("res://maps/island.gd")
const Props := preload("res://maps/diorama_props.gd")
const Match := preload("res://game/skirmish.gd")
const Models := preload("res://rendering/models.gd")
const WATER := preload("res://maps/shoreline.gdshader")
const WATER_SIZE := 190.0

var _islands: Array[Island] = []
var _props := Props.new()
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
	var height := -INF
	for island in _islands:
		height = maxf(height, island.ground_height(point))
	if height < 0.15 and absf(point.x) <= 16.0 and absf(point.y - _ford_z(point.x)) <= 1.65:
		return 0.16
	return height


func walkable(cell: Vector2i, naval: bool, placement: bool) -> bool:
	var point := Vector2(cell)
	var height := ground_height(point)
	if naval:
		return height < 0.15 and (not placement or _near_shore(point))
	return height > (0.65 if placement else 0.15)


func _near_shore(point: Vector2) -> bool:
	for island in _islands:
		if point.distance_squared_to(island.center) < 760 and island.shore_distance_squared(point) < 16.0:
			return true
	return false


func ground_position(point: Vector2, naval := false) -> Vector3:
	return Vector3(point.x, 0.11 if naval else maxf(0.15, ground_height(point)), point.y)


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
	return 1.3 + x * 0.18 + sin(x * 0.32) * 1.2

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
	sun.directional_shadow_max_distance = 175.0
	sun.directional_shadow_split_1 = 0.58
	add_child(sun)

func _make_islands() -> Array[Island]:
	return [
		Island.new(Vector2(-33.5, -5), Vector2(25, 23), 0.12, 1.0, Vector2(0.98, 0.20)),
		Island.new(Vector2(33, 6), Vector2(24.3, 22), 2.9, 1.18, Vector2(-0.99, -0.14), true),
		Island.new(Vector2(-4, -29), Vector2(5.2, 3.5), 2.0, 0.32),
		Island.new(Vector2(11, 30), Vector2(5.8, 4.1), 5.2, 0.39),
		Island.new(Vector2(-55, 23), Vector2(5.5, 3.6), 3.2, 0.33),
		Island.new(Vector2(51, -22), Vector2(4.2, 5.1), 1.2, 0.36),
	]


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
	const RESOLUTION := 192
	var image := Image.create_empty(RESOLUTION, RESOLUTION, false, Image.FORMAT_RG8)
	for y in RESOLUTION:
		var z := ((float(y) + 0.5) / RESOLUTION - 0.5) * WATER_SIZE
		for x in RESOLUTION:
			var point := Vector2(((float(x) + 0.5) / RESOLUTION - 0.5) * WATER_SIZE, z)
			var nearest := 256.0
			for island in _islands:
				if point.distance_squared_to(island.center) < 2600.0:
					nearest = minf(nearest, island.shore_distance_squared(point))
			var shore := sqrt(nearest)
			var ford_center := _ford_z(point.x)
			var ford := smoothstep(2.2, 7.3, absf(point.y - ford_center))
			var ford_edge := smoothstep(10.0, 19.0, absf(point.x))
			var depth := minf(shore * 1.30, lerpf(1.15, 16.0, maxf(ford, ford_edge)))
			image.set_pixel(x, y, Color(shore / 16.0, depth / 16.0, 0.0))
	return ImageTexture.create_from_image(image)

func _add_landmarks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21417
	for index in _islands.size():
		var island := _islands[index]
		if index < 2:
			var west := index == 0
			var toward_ford := 1.0 if west else -1.0
			_add_path(island, toward_ford, rng)
			_scatter(island, rng, toward_ford, 116, true)
		else:
			_scatter(island, rng, 0.0, 15, false)
	for index in 16:
		var x := lerpf(-9.5, 10.0, float(index) / 15.0)
		var z := _ford_z(x)
		var stone := Color("#bfc39a").lightened(rng.randf_range(-0.12, 0.12))
		_props.add_shape("rock", Vector3(x, 0.07, z + rng.randf_range(-0.63, 0.63)),
			Vector3(rng.randf_range(0.71, 1.72), rng.randf_range(0.26, 0.51),
				rng.randf_range(0.80, 1.86)), stone, rng.randf_range(0.0, TAU))

func _add_path(island: Island, direction: float, rng: RandomNumberGenerator) -> void:
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLES)
	var previous := PackedVector3Array()
	for index in 128:
		var fraction := float(index) / 127.0
		var x := island.center.x + direction * lerpf(5.85, 24.0, fraction)
		var z := island.center.y + direction * sin(fraction * PI * 0.86) * 5.1
		var cross_section := PackedVector3Array()
		for side in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			var point := Vector2(x, z + side * (0.80 + 0.12 * cos(fraction * 46.0)))
			var height := island.ground_height(point)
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
				if direction < 0.0:
					cells.reverse()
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

func _scatter(island: Island, rng: RandomNumberGenerator, toward_ford: float,
		attempts: int, large: bool) -> void:
	var spacing := 23.0 if large else 4.4
	var occupied := PackedVector2Array()
	for index in attempts:
		var offset := Vector2(rng.randf_range(-spacing, spacing),
			rng.randf_range(-spacing, spacing))
		if large and absf(offset.x) < 8.0 and absf(offset.y) < 7.5:
			continue
		if large and offset.x * toward_ford > 4.0 and absf(offset.y - toward_ford * 3.0) < 3.6:
			continue
		if _near_prop(offset, occupied, 1.7 if large else 0.95):
			continue
		var point := island.center + offset
		var height := island.ground_height(point)
		if height < 0.22:
			continue
		occupied.append(offset)
		var position := Vector3(point.x, height, point.y)
		var size_factor := rng.randf_range(0.68, 1.28) * (1.0 if large else 0.73)
		if height > (0.52 if large else 0.66) and rng.randf() < 0.77:
			var tree := models.make("oak_tree" if index % 4 == 0 else "pine_tree")
			tree.position = position
			tree.scale *= size_factor
			tree.rotation.y = rng.randf_range(0.0, TAU)
			add_child(tree)
		else:
			var tint := Color("#8e9b8a").lightened(rng.randf_range(-0.16, 0.12))
			_props.add_shape("rock", position + Vector3.UP * 0.12,
				Vector3(1.5, 0.85, 1.12) * size_factor, tint, rng.randf_range(0.0, TAU))

func _near_prop(point: Vector2, occupied: PackedVector2Array, spacing: float) -> bool:
	for other in occupied:
		if point.distance_squared_to(other) < spacing * spacing:
			return true
	return false
