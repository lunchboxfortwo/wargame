extends "res://maps/archipelago_river.gd"

const Sites := preload("res://sim/strategic_sites.gd")
const MESH_BOUNDS := Rect2i(Grid.BOUNDS.position - Vector2i(5, 5), Grid.BOUNDS.size + Vector2i(11, 11))
const MESH_STEP := 2


func _ready() -> void:
	if not preview_only and match_settings.is_empty():
		match_settings = {"player": "teutons", "opponent": "ottomans", "difficulty": 1}
	super._ready()


# Keep exact one-cell height interpolation for gameplay as the visual mesh uses larger triangles.
func ground_height(point: Vector2) -> float:
	var cell := point.floor()
	var fraction := point - cell
	var a := _height_at(cell)
	var d := _height_at(cell + Vector2.ONE)
	if fraction.x > fraction.y:
		var b := _height_at(cell + Vector2.RIGHT)
		return a + fraction.x * (b - a) + fraction.y * (d - b)
	var c := _height_at(cell + Vector2.DOWN)
	return a + fraction.y * (c - a) + fraction.x * (d - c)


func _height_at(point: Vector2) -> float:
	return lerpf(-2.6, 1.15, smoothstep(-3.0, 4.5, _shore_distance(point)))


func _shore_distance(point: Vector2) -> float:
	return 37.0 - Vector2(point.x * 0.57, point.y).length()


func _near_shore(point: Vector2) -> bool:
	return _shore_distance(point) > -4.8


func tower_ramp(_cell: Vector2i) -> bool:
	return false


func _terrain_color(point: Vector2, height: float, grade: float) -> Color:
	if height < 0.86:
		return Color("#d6bb83")
	return Color("#abac5a").lerp(Color("#817e4d"), smoothstep(0.36, 0.85, grade + sin(point.x * 0.18 + point.y * 0.27) * 0.14))


func _add_terrain() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in range(MESH_BOUNDS.position.y, MESH_BOUNDS.end.y, MESH_STEP):
		for x in range(MESH_BOUNDS.position.x, MESH_BOUNDS.end.x, MESH_STEP):
			var point := Vector2(x, z)
			var a := _vertex(point)
			var b := _vertex(point + Vector2.RIGHT * MESH_STEP)
			var c := _vertex(point + Vector2.DOWN * MESH_STEP)
			var d := _vertex(point + Vector2.ONE * MESH_STEP)
			_triangle(surface, a, b, d, 0.0)
			_triangle(surface, a, d, c, 1.0)
	var terrain := MeshInstance3D.new()
	terrain.name = "Terrain"
	terrain.mesh = surface.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.92
	terrain.material_override = material
	add_child(terrain)


func _vertex(point: Vector2) -> Vector3:
	return Vector3(point.x, _height_at(point), point.y)


func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, face: float) -> void:
	var center := (a + b + c) / 3.0
	var normal := (c - a).cross(b - a).normalized()
	var color := _terrain_color(Vector2(center.x, center.z), center.y, 1.0 - normal.y)
	color = color.lightened(0.026 * sin(center.x * 12.71 + center.z * 9.97 + face))
	for vertex in [a, b, c]:
		surface.set_color(color)
		surface.set_normal(normal)
		surface.add_vertex(vertex)


func _make_bathymetry() -> ImageTexture:
	const RESOLUTION := BATHYMETRY_RESOLUTION
	var image := Image.create_empty(RESOLUTION, RESOLUTION, false, Image.FORMAT_RG8)
	for z in RESOLUTION:
		for x in RESOLUTION:
			var point := (Vector2(x + 0.5, z + 0.5) / RESOLUTION - Vector2.ONE * 0.5) * WATER_SIZE
			var shore := absf(_shore_distance(point) - 2.0)
			image.set_pixel(x, z, Color(shore / 16.0, shore / 12.0, 0.0))
	return ImageTexture.create_from_image(image)


func _rock(point: Vector2, dimensions: Vector3, color: Color, yaw := 0.0) -> void:
	_props.add_shape("rock", ground_position(point) + Vector3.UP * dimensions.y * 0.19, dimensions, color, yaw)
