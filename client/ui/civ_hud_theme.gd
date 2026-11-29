extends RefCounted

const ROOT := "res://assets/ui/"
const CIVS := preload("res://data/civilizations.gd")

var pale_tabs: bool
var _textures := {}
var _styles := {}
var _folder: String


func _init(civ: String) -> void:
	pale_tabs = civ in ["ottomans", "japanese"]
	_folder = ROOT + "skins/" + (civ if civ in CIVS.IDS else "teutons") + "/"


func texture(name: String) -> Texture2D:
	return _load(_folder + name + ".png")


func icon(name: String) -> Texture2D:
	return _load(ROOT + "icons/" + name.to_lower() + ".png")


func model(kind: String) -> Texture2D:
	return _load(ROOT + "icons/models/" + kind + ".png")


func style(name: String) -> StyleBoxTexture:
	if not _styles.has(name):
		var box := StyleBoxTexture.new()
		box.texture = texture(name)
		var frame := name == "frame"
		var margin := 30.0 if frame else 13.0
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			box.set_texture_margin(side, margin)
			box.set_content_margin(side, margin - 3.0)
		if frame:
			box.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
			box.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
		_styles[name] = box
	return _styles[name]


func _load(path: String) -> Texture2D:
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]
