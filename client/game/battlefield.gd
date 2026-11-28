extends Node3D

const World := preload("res://sim/world.gd")
const Actor := preload("res://sim/actor.gd")
const View := preload("res://rendering/battle_view.gd")
const Overlay := preload("res://rendering/battle_overlay.gd")
const Audio := preload("res://audio/sfx.gd")

var map
var camera
var world: World
var battle: View
var overlay: Overlay
var selected: Array = []
var views: Dictionary:
	get: return battle.actors

var _drag_start := Vector2.ZERO


func _open_battlefield() -> void:
	battle = View.new()
	battle.game = self
	battle.map = map
	add_child(battle)

	var overlays := CanvasLayer.new()
	overlays.layer = 1
	add_child(overlays)
	overlay = Overlay.new()
	overlay.game = self
	overlays.add_child(overlay)

	camera.tapped.connect(_tap)
	camera.drag_started.connect(_start_drag)
	camera.drag_updated.connect(_update_drag)
	camera.drag_finished.connect(_finish_drag)


func screen_center(id: int, over := false) -> Vector2:
	var view: Dictionary = views[id]
	var height: float = view.height + 0.28 if over else view.height * 0.46
	return camera.unproject_position(view.root.position + Vector3.UP * height)


func _pick_actor(screen: Vector2) -> Actor:
	var best: Actor
	var best_score := INF
	for id in views:
		var actor: Actor = world.actors.get(id)
		if not actor or actor.carrier != 0:
			continue
		var info: Dictionary = views[id]
		var origin: Vector3 = info.root.position
		var center := screen_center(id)
		var right: Vector2 = camera.unproject_position(origin + camera.global_basis.x * info.radius)
		var feet: Vector2 = camera.unproject_position(origin)
		var extent := Vector2(maxf(19.0, absf(right.x - feet.x) + 8.0),
			maxf(22.0, absf(center.y - feet.y) + 10.0))
		var distance := ((screen - center) / extent).length()
		if distance <= 1.0 and distance < best_score:
			best = actor
			best_score = distance
	return best


func _tap(_screen: Vector2) -> void:
	pass


func _start_drag(screen: Vector2) -> void:
	_drag_start = screen


func _update_drag(screen: Vector2) -> void:
	overlay.marquee = Rect2(_drag_start, screen - _drag_start).abs()


func _finish_drag(screen: Vector2, canceled: bool) -> void:
	overlay.marquee = Rect2()
	if canceled:
		return
	var ids := []
	var rectangle := Rect2(_drag_start, screen - _drag_start).abs()
	for id in views:
		var actor: Actor = world.actors.get(id)
		if actor and actor.faction == _controlled_faction() and actor.is_unit() and rectangle.has_point(screen_center(id)):
			ids.append(id)
	_select(ids)


func _controlled_faction() -> int:
	return 0


func _select(ids: Array) -> void:
	selected = ids
