extends Node3D

const MAP_SCENES := {
	"archipelago_river": preload("res://maps/archipelago_river.tscn"),
	"twin_castles": preload("res://maps/twin_castles.tscn"),
	"frostfjord_crossing": preload("res://maps/frostfjord_crossing.tscn"),
	"three_beacons": preload("res://maps/three_beacons.tscn"),
	"citadel_of_the_sun": preload("res://maps/citadel_of_the_sun.tscn"),
}
const Online := preload("res://ui/online_lobbies.gd")
const OnlineMatch := preload("online_match.gd")
const Session := preload("res://net/online_session.gd")
const Menu := preload("res://ui/skirmish_menu.gd")
const Audio := preload("res://audio/sfx.gd")
const Directory := preload("res://net/lobby_directory.gd")
const Prefs := preload("res://net/preferences.gd")

var settings := {"player": "teutons", "opponent": "ottomans", "map": "archipelago_river", "difficulty": 1}
var arena
var menu: Menu
var online: Online
var online_match: OnlineMatch


func _ready() -> void:
	menu = Menu.new()
	menu.layer = 10
	menu.launcher = self
	add_child(menu)
	show_setup()


func show_setup() -> void:
	if is_instance_valid(online):
		remove_child(online)
		online.queue_free()
		online = null
	_open_map(true)
	Audio.play_music("menu")
	menu.show_setup(settings)


func preview_map() -> void:
	_open_map(true)


static func broodwar_url(server_url: String) -> String:
	var base := Directory.server_url(server_url)
	if base.is_empty() or base.contains("\\") or base.contains("\t") or base.contains("\n") or base.contains("\r"):
		return ""
	var authority := base.get_slice("://", 1).get_slice("/", 0)
	var pattern := RegEx.create_from_string("^(\\[[0-9a-fA-F:.]+\\]|[a-zA-Z0-9._-]+)(?::([0-9]+))?$")
	var match_info := pattern.search(authority)
	if match_info == null:
		return ""
	var host := match_info.get_string(1)
	if host.begins_with("[") and not host.substr(1, host.length() - 2).is_valid_ip_address():
		return ""
	var port := match_info.get_string(2)
	if not port.is_empty() and (port.to_int() < 1 or port.to_int() > 65535):
		return ""
	return base + "/broodwar/"


func _broodwar_plugin() -> Object:
	if Engine.has_singleton("WargameBroodWar"):
		return Engine.get_singleton("WargameBroodWar")
	return null


func open_broodwar() -> void:
	var plugin := _broodwar_plugin()
	if plugin != null and plugin.hasBundledBroodWar():
		plugin.openBroodWar()
		return
	var url := broodwar_url(Prefs.load_values(Prefs.PATH, "").server)
	if url.is_empty():
		menu.open_broodwar_settings()
	elif OS.shell_open(url) != OK:
		menu.open_broodwar_settings("Could not open Brood War in your browser.")


func start_match() -> void:
	menu.hide_menu()
	_open_map(false)
	arena.skirmish.ended.connect(menu.show_result)


func show_online() -> void:
	menu.hide_menu()
	online = Online.new()
	online.layer = 10
	online.offline_requested.connect(show_setup)
	online.match_requested.connect(_start_online)
	add_child(online)


func _start_online(session: Session) -> void:
	session.reparent(self)
	if arena.map_id != session.room.mapId:
		_open_map(true, session.room.mapId)
	arena._camera.set_process_input(true)
	arena._camera.set_process_unhandled_input(true)
	online_match = OnlineMatch.new()
	online_match.session = session
	online_match.map = arena
	online_match.camera = arena._camera
	online_match.leave_requested.connect(_leave_online)
	arena.add_child(online_match)
	session.snapshot_received.connect(_update_online_music)
	session.delta_received.connect(_on_online_delta)
	_update_online_music()


func _on_online_delta(_delta: Dictionary) -> void:
	_update_online_music()


func _update_online_music() -> void:
	if is_instance_valid(online_match) and not online_match._result.is_empty():
		Audio.play_music("menu")


func _leave_online() -> void:
	online_match.session.snapshot_received.disconnect(_update_online_music)
	online_match.session.delta_received.disconnect(_on_online_delta)
	online_match.session.leave()
	online_match = null
	_open_map(true)
	Audio.play_music("menu")
	online.show_browser()


func _open_map(preview: bool, map_id := "") -> void:
	if is_instance_valid(arena):
		remove_child(arena)
		arena.queue_free()
	var id: String = settings.map if map_id.is_empty() else map_id
	var scene: PackedScene = MAP_SCENES.get(id, MAP_SCENES.archipelago_river)
	arena = scene.instantiate()
	arena.preview_only = preview
	arena.match_settings = settings.duplicate()
	add_child(arena)
	if preview:
		arena._camera.set_process_input(false)
		arena._camera.set_process_unhandled_input(false)
