extends RefCounted

const DIRECTORY := "res://assets/models/"
const MANIFEST := "res://assets/models/manifest.json"

var entries := {}
var colors: Array[Color] = []
var _scenes := {}
var _materials := {}


func _init() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	for model in manifest.models:
		entries[model.id] = model
	for faction in ["Red", "Blue", "Gold", "Emerald"]:
		colors.append(Color(manifest.team_colors_srgb[faction]))


func make(kind: String, faction := -1) -> Node3D:
	if not _scenes.has(kind):
		var entry: Dictionary = entries[kind]
		_scenes[kind] = load(DIRECTORY + entry.path)
	var model: Node3D = _scenes[kind].instantiate()
	if faction >= 0:
		_tint(model, faction)
		for child in model.find_children("*", "MeshInstance3D", true, false):
			_tint(child, faction)
	return model


func dimensions(kind: String) -> Vector3:
	var xyz: Array = entries[kind].size_xyz
	return Vector3(xyz[0], xyz[1], xyz[2])


func _tint(node: Node3D, faction: int) -> void:
	var mesh := node as MeshInstance3D
	if not mesh or not mesh.mesh:
		return
	for surface in mesh.mesh.get_surface_count():
		var material := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		if not material or material.resource_name != "FactionColor":
			continue
		var key := Vector2i(material.get_instance_id(), faction)
		if not _materials.has(key):
			var tint := material.duplicate() as StandardMaterial3D
			tint.albedo_color = colors[faction]
			_materials[key] = tint
		mesh.set_surface_override_material(surface, _materials[key])
