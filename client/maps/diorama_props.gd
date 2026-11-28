extends RefCounted

var _batches := {}

func add_shape(shape: String, position: Vector3, dimensions: Vector3, color: Color,
		yaw: float = 0.0) -> void:
	if not _batches.has(shape):
		_batches[shape] = []
	_batches[shape].append([
		Transform3D(Basis(Vector3.UP, yaw).scaled_local(dimensions), position),
		color.srgb_to_linear(),
	])

func add_to(parent: Node3D) -> void:
	for shape in _batches:
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.use_colors = true
		mesh.mesh = _primitive(shape)
		var entries: Array = _batches[shape]
		mesh.instance_count = entries.size()
		for index in entries.size():
			mesh.set_instance_transform(index, entries[index][0])
			mesh.set_instance_color(index, entries[index][1])
		var batch := MultiMeshInstance3D.new()
		batch.name = "Props" + String(shape).capitalize()
		batch.multimesh = mesh
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 0.92
		batch.material_override = material
		parent.add_child(batch)

func _primitive(shape: String) -> Mesh:
	if shape == "box":
		return BoxMesh.new()
	var rock := SphereMesh.new()
	rock.height = 1.0
	rock.radial_segments = 7
	rock.rings = 2
	return _faceted(rock)

func _faceted(primitive: PrimitiveMesh) -> Mesh:
	var arrays := primitive.get_mesh_arrays()
	return _custom_mesh(arrays[Mesh.ARRAY_VERTEX], Array(arrays[Mesh.ARRAY_INDEX]))

func _custom_mesh(points: PackedVector3Array, indices: Array) -> Mesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	for index in indices:
		var vertex := points[index]
		surface.add_vertex(vertex)
	surface.generate_normals()
	return surface.commit()
