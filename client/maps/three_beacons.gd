extends "res://maps/strategic_terrain.gd"

var _beacon_lights: Array[StandardMaterial3D] = []


func _init() -> void:
	map_id = "three_beacons"
	map_name = "Three Beacons"


func _shore_distance(point: Vector2) -> float:
	point /= MAP_SCALE
	var bay := point.distance_to(Vector2(2, 43)) - 23.0 + 1.7 * sin(point.x * 0.21)
	var edge := 38.0 - Vector2(point.x * 0.56, point.y + 1.0).length()
	return minf(edge, bay)


func _height_at(point: Vector2) -> float:
	var base := super._height_at(point)
	point /= MAP_SCALE
	var ridge := 4.55 * (1.0 - smoothstep(0.27, 1.0, Vector2(point.x / 28.0, (point.y + 21) / 12.0).length()))
	var ruins := 2.1 * (1.0 - smoothstep(0.37, 1.0, Vector2(point.x / 15.0, point.y / 10.5).length()))
	var rolls := 0.4 * (1.0 + cos(point.x * 0.24 - point.y * 0.17))
	var terrace := 0.0
	var world_point := point * MAP_SCALE
	for site: Vector2 in Sites.EXPANSIONS["three_beacons"]:
		var distance := minf(site.distance_to(world_point), site.distance_to(-world_point))
		terrace = maxf(terrace, 0.68 * (1.0 - smoothstep(5.0, 11.0, distance)))
	return base + (ridge + ruins + rolls + terrace) * smoothstep(0.4, 1.13, base)


func walkable(cell: Vector2i, naval: bool, placement: bool) -> bool:
	if not naval and placement:
		for point: Vector2 in Sites.BEACONS.values():
			if point.distance_squared_to(Vector2(cell)) <= 4.0:
				return false
	return super.walkable(cell, naval, placement)


func _add_landmarks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 43872
	for at: Vector2 in Sites.BEACONS.values():
		_add_beacon(at)
		for corner in 8:
			var angle := TAU * corner / 8.0 + 0.10
			var point := at + Vector2.from_angle(angle) * rng.randf_range(5.6, 6.6)
			if ground_height(point) > 0.65:
				_rock(point, Vector3(0.9, rng.randf_range(0.5, 1.65), 0.85), Color("#9f9371"), angle)
	for at in [Vector2(-9, -3), Vector2(-8, 3), Vector2(9, -3), Vector2(8, 3)]:
		var base := ground_position(at)
		_props.add_shape("box", base + Vector3.UP * 0.44, Vector3(1.2, 0.88, 1.2), Color("#baab87"), 0.18)
		_props.add_shape("box", base + Vector3.UP * 1.25, Vector3(0.76, 1.45, 0.78), Color("#a99e80"), 0.18)


func _add_beacon(at: Vector2) -> void:
	var base := ground_position(at)
	_props.add_shape("box", base + Vector3.UP * 0.18, Vector3(2.7, 0.42, 2.7), Color("#aa9b76"), PI * 0.25)
	_props.add_shape("box", base + Vector3.UP * 1.55, Vector3(1.12, 2.75, 1.12), Color("#c5b28b"), PI * 0.25)
	_props.add_shape("box", base + Vector3.UP * 3.05, Vector3(1.56, 0.34, 1.56), Color("#8c7150"), PI * 0.25)

	var material := StandardMaterial3D.new()
	material.emission_enabled = true
	material.emission_energy_multiplier = 0.75
	_beacon_lights.append(material)
	var glow := SphereMesh.new()
	glow.radius = 0.47
	glow.height = 1.34
	glow.radial_segments = 7
	glow.rings = 3
	var brazier := MeshInstance3D.new()
	brazier.mesh = glow
	brazier.material_override = material
	brazier.position = base + Vector3.UP * 3.66
	add_child(brazier)

	var ring := SurfaceTool.new()
	ring.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in 48:
		var a := Vector2.from_angle(TAU * index / 48.0)
		var b := Vector2.from_angle(TAU * (index + 1) / 48.0)
		for point in [at + a * 4.12, at + a * 4.5, at + b * 4.5,
				at + a * 4.12, at + b * 4.5, at + b * 4.12]:
			ring.set_normal(Vector3.UP)
			ring.add_vertex(ground_position(point) + Vector3.UP * 0.16)
	var marker := MeshInstance3D.new()
	marker.mesh = ring.commit()
	marker.material_override = material
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marker)
	_tint(material, -1)


func refresh_beacons(beacons: Array) -> void:
	for index in beacons.size():
		_tint(_beacon_lights[index], beacons[index].owner)


func _tint(material: StandardMaterial3D, owner: int) -> void:
	var color := Color("#ffe5a1") if owner < 0 else models.colors[owner].lightened(0.26)
	if material.albedo_color != color:
		material.albedo_color = color
		material.emission = color
