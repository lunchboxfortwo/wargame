extends "res://maps/strategic_terrain.gd"

const ICE_WIDTH := 3.3


func _init() -> void:
	map_id = "frostfjord_crossing"
	map_name = "Frostfjord Crossing"


func _shore_distance(point: Vector2) -> float:
	point /= MAP_SCALE
	var bank := 9.5 + sin(point.y * 0.19 + signf(point.x)) * 2.7 + cos(point.y * 0.42) * 1.3
	var outer := 34.0 - Vector2((absf(point.x) - 34.0) * 0.99, point.y * 1.01).length()
	return minf(absf(point.x) - bank, outer)


func _ice_distance(point: Vector2) -> float:
	var distance := INF
	for crossing: int in Sites.ICE_CROSSINGS:
		distance = minf(distance, absf(point.y - crossing + 0.35 * sin(point.x * 0.63)))
	return distance


func _height_at(point: Vector2) -> float:
	var height := super._height_at(point)
	if absf(point.x) <= 30.0:
		var deck := lerpf(0.79, -2.7, smoothstep(ICE_WIDTH - 0.45, ICE_WIDTH + 1.15, _ice_distance(point)))
		height = maxf(height, deck)
	var local := (point / MAP_SCALE).abs()
	var ridge := local - Vector2(29.0, 24.0)
	return height + 4.7 * (1.0 - smoothstep(0.1, 1.0, Vector2(ridge.x / 18.0, ridge.y / 6.4).length()))


func walkable(cell: Vector2i, naval: bool, placement: bool) -> bool:
	if not naval and placement and abs(cell.x) < 24 and _ice_distance(Vector2(cell)) < ICE_WIDTH + 1.0:
		return false
	if naval and not placement and abs(cell.x) <= 30 and _ice_distance(Vector2(cell)) < ICE_WIDTH + 1.0:
		return super._height_at(Vector2(cell)) < 0.15
	return super.walkable(cell, naval, placement)


func _terrain_color(point: Vector2, height: float, grade: float) -> Color:
	if absf(point.x) < 29.0 and _ice_distance(point) < ICE_WIDTH + 0.45 and height < 1.01:
		return Color("#5eabc7").lerp(Color("#add9ef"), smoothstep(0.13, 0.79, height))
	if height < 0.72:
		return Color("#839aa6")
	return Color("#e7f3f5").lerp(Color("#6c859e"), smoothstep(0.03, 0.29, grade))


func _add_water() -> void:
	super._add_water()
	var material: ShaderMaterial = get_node("River").material_override
	material.set_shader_parameter("deep", Color("#123e56"))
	material.set_shader_parameter("middle", Color("#26758b"))
	material.set_shader_parameter("shallow", Color("#81bcc5"))


func _add_landmarks() -> void:
	for crossing: int in Sites.ICE_CROSSINGS:
		for x in range(-18, 19, 3):
			var side := -1 if posmod(x, 4) == 0 else 1
			var point := Vector2(x, crossing + side * 2.55)
			var width := 0.45 + 0.22 * cos(float(x))
			_rock(point, Vector3(width, 0.42, 0.62), Color("#b2edfb"), x)
	for side in [-1, 1]:
		for index in 11:
			var point := Vector2(side * (17.0 + index * 2.8), side * (25.1 + sin(index * 1.9) * 2.4)) * MAP_SCALE
			_rock(point, Vector3(2.5, 1.4, 2.0), Color("#8598aa"), index)


func make_actor_model(kind: String, faction: int) -> Node3D:
	if kind != "pine_tree":
		return super.make_actor_model(kind, faction)
	var tree := Node3D.new()
	var trunk := BoxMesh.new()
	trunk.size = Vector3(0.18, 1.02, 0.18)
	_tree_piece(tree, trunk, Color("#574943"), 0.51)
	for index in 3:
		var needles := CylinderMesh.new()
		needles.radial_segments = 5
		needles.top_radius = 0.0
		needles.bottom_radius = 0.66 - index * 0.13
		needles.height = 0.98 - index * 0.10
		var height := 1.05 + index * 0.51
		_tree_piece(tree, needles, Color("#325c64"), height)
		var frost := needles.duplicate() as CylinderMesh
		frost.bottom_radius *= 0.77
		frost.height *= 0.84
		_tree_piece(tree, frost, Color("#ddf3f6"), height + 0.13)
	return tree


func _tree_piece(tree: Node3D, mesh: PrimitiveMesh, color: Color, height: float) -> void:
	var model := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.93
	mesh.material = material
	model.mesh = mesh
	model.position.y = height
	tree.add_child(model)
