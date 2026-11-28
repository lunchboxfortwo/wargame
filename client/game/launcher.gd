extends Node3D

const ARCHIPELAGO := preload("res://maps/archipelago_river.tscn")
const TWIN_CASTLES := preload("res://maps/twin_castles.tscn")
const Menu := preload("res://ui/skirmish_menu.gd")

var settings := {"player": "teutons", "opponent": "ottomans", "map": "archipelago_river", "difficulty": 1}
var arena
var menu: Menu


func _ready() -> void:
	menu = Menu.new()
	menu.layer = 10
	menu.launcher = self
	add_child(menu)
	show_setup()


func show_setup() -> void:
	_open_map(true)
	menu.show_setup(settings)


func preview_map() -> void:
	_open_map(true)


func start_match() -> void:
	menu.hide_menu()
	_open_map(false)
	arena.skirmish.ended.connect(menu.show_result)


func _open_map(preview: bool) -> void:
	if is_instance_valid(arena):
		remove_child(arena)
		arena.queue_free()
	var scene := TWIN_CASTLES if settings.map == "twin_castles" else ARCHIPELAGO
	arena = scene.instantiate()
	arena.preview_only = preview
	arena.match_settings = settings.duplicate()
	add_child(arena)
	if preview:
		arena._camera.set_process_input(false)
		arena._camera.set_process_unhandled_input(false)
