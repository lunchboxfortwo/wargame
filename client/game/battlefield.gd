extends Node3D

const World := preload("res://sim/world.gd")
const Actor := preload("res://sim/actor.gd")
const View := preload("res://rendering/battle_view.gd")
const Overlay := preload("res://rendering/battle_overlay.gd")
const Audio := preload("res://audio/sfx.gd")
const Catalog := preload("res://data/roster.gd")
const Hud := preload("res://ui/map_hud.gd")

var map
var camera
var world: World
var battle: View
var overlay: Overlay
var selected: Array = []
var views: Dictionary:
	get: return battle.actors

var menu := ""
var placement_kind := ""
var plan := {}
var chain := false
var _preview_start := Vector2i.ZERO
var _preview_end := Vector2i.ZERO
var _preview_dragging := false
var _drag_start := Vector2.ZERO
var _last_tap := -1000
var _last_tap_kind := ""
var _last_tap_point := Vector2.ZERO
var _idle_index := 0
var _squads := [[], []]
var online := false
var hud: Hud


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
	Audio.play_music("battle")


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
	if not placement_kind.is_empty():
		_preview_start = Vector2i(map.pick_ground(screen).round())
		_preview_dragging = true
		_update_drag(screen)
		return
	_drag_start = screen


func _update_drag(screen: Vector2) -> void:
	if _preview_dragging:
		_preview_end = Vector2i(map.pick_ground(screen).round())
		_update_plan()
		_refresh_controls()
	else:
		overlay.marquee = Rect2(_drag_start, screen - _drag_start).abs()


func _finish_drag(screen: Vector2, canceled: bool) -> void:
	if _preview_dragging:
		if canceled:
			plan = {}
			battle.show_plan(plan)
		else:
			_update_drag(screen)
		_preview_dragging = false
		_refresh_controls()
		return
	overlay.marquee = Rect2()
	if canceled or not placement_kind.is_empty():
		return
	var ids := []
	_last_tap_kind = ""
	var rectangle := Rect2(_drag_start, screen - _drag_start).abs()
	for id in views:
		var actor: Actor = world.actors.get(id)
		if actor and actor.faction == _controlled_faction() and actor.is_unit() and rectangle.has_point(screen_center(id)):
			ids.append(id)
	_select_from_input(ids)


func _controlled_faction() -> int:
	return 0


func _select(ids: Array) -> void:
	selected = ids


func _select_from_input(ids: Array) -> void:
	_select(ids)
	var actor := primary_actor()
	if _can_speak(actor):
		Audio.play_voice(actor.kind, "select")


func _can_speak(actor: Actor) -> bool:
	return actor != null and actor.is_unit() and actor.hp > 0 \
		and actor.carrier == 0 and actor.faction == _controlled_faction()


func primary_actor() -> Actor:
	return world.actors.get(selected[0]) if not selected.is_empty() else null


func selection_is_same_kind() -> bool:
	var actor := primary_actor()
	return actor != null and selected.all(func(id): return world.actors.has(id) and world.actors[id].kind == actor.kind)


func toggle_select() -> void:
	if not placement_kind.is_empty():
		back()
	camera.set_select_once(not camera.select_once)


func frame_match() -> void:
	var faction := _controlled_faction()
	var home: Actor
	for actor: Actor in world.actors.values():
		if actor.kind == "keep" and actor.faction == faction:
			home = actor
			break
	if not home:
		return
	var opponent: Actor
	for actor: Actor in world.actors.values():
		if actor.kind != "keep" or world.allied(faction, actor.faction):
			continue
		if not opponent:
			opponent = actor
			continue
		var across := home.position.x * actor.position.x < 0
		var other_across := home.position.x * opponent.position.x < 0
		if (across and not other_across) or (across == other_across
			and home.position.distance_squared_to(actor.position) < home.position.distance_squared_to(opponent.position)):
			opponent = actor
	var enemy := opponent.position if opponent else Vector2(-home.position.x, home.position.y)
	camera.frame_match(home.position, enemy)


func select_keep() -> void:
	for actor: Actor in world.actors.values():
		if actor.faction == _controlled_faction() and actor.kind == "keep":
			_select([actor.id])
			camera.focus_at(actor.position)
			return


func select_idle() -> void:
	var ids := world.idle_workers(_controlled_faction())
	if ids.is_empty():
		return
	var id: int = ids[_idle_index % ids.size()]
	_idle_index += 1
	_select_from_input([id])
	camera.focus_at(world.actors[id].position)


func _army_ids() -> Array:
	var ids := []
	for actor: Actor in world.actors.values():
		if actor.faction == _controlled_faction() and actor.hp > 0 and actor.carrier == 0 			and actor.is_unit() and actor.definition.has("attack") and actor.kind != "peasant":
			ids.append(actor.id)
	return ids


func select_army() -> void:
	_select_from_input(_army_ids())


func unit_types() -> Array:
	var kinds := []
	for id in _army_ids():
		var kind: String = world.actors[id].kind
		if not kind in kinds:
			kinds.append(kind)
	kinds.sort()
	return kinds


func filter_units(kind: String) -> void:
	var faction := _controlled_faction()
	var ids := selected.filter(func(id):
		var actor: Actor = world.actors.get(id)
		return actor and actor.is_unit() and actor.kind == kind)
	if ids.is_empty():
		ids = world.actors.keys().filter(func(id):
			var actor: Actor = world.actors[id]
			return actor.faction == faction and actor.carrier == 0 and actor.is_unit() and actor.kind == kind)
	_select_from_input(ids)


func squad_ids(index: int) -> Array:
	return _squads[index].filter(func(id):
		var actor: Actor = world.actors.get(id)
		return actor and actor.hp > 0 and actor.carrier == 0)


func save_squad(index: int) -> void:
	var army := _army_ids()
	var ids := selected.filter(func(id): return id in army)
	if not ids.is_empty():
		_squads[index] = ids


func select_squad(index: int) -> void:
	var ids := squad_ids(index)
	if ids.is_empty():
		var army := _army_ids()
		var middle := ceili(army.size() * 0.5)
		# Initialize empty squads to separate halves of the army.
		ids = army.slice(0, middle) if index == 0 else army.slice(middle)
		_squads[index] = ids
	_select_from_input(ids)


func _select_tap(actor: Actor, screen: Vector2) -> void:
	var now := Time.get_ticks_msec()
	var ids := [actor.id]
	if actor.is_unit() and _last_tap_kind == actor.kind and now - _last_tap < 390 and screen.distance_to(_last_tap_point) < 64.0:
		var viewport := get_viewport().get_visible_rect()
		ids.clear()
		for id in views:
			var candidate: Actor = world.actors[id]
			if candidate.faction == _controlled_faction() and candidate.kind == actor.kind and viewport.has_point(screen_center(id)):
				ids.append(id)
	_last_tap = now
	_last_tap_kind = actor.kind if actor.is_unit() else ""
	_last_tap_point = screen
	_select_from_input(ids)


func open_menu(screen: String) -> void:
	_clear_placement()
	camera.set_select_once(false)
	menu = screen
	_refresh_controls()


func toggle_build() -> void:
	open_menu("" if menu in ["build", "walls"] else "build")


func arm_placement(kind: String) -> void:
	_clear_placement()
	menu = "placement"
	placement_kind = kind
	camera.placement_mode = true
	camera.set_select_once(false)
	_refresh_controls()


func back() -> void:
	open_menu("build" if menu == "placement" else "")


func toggle_chain() -> void:
	chain = not chain
	_refresh_controls()


func _clear_placement() -> void:
	placement_kind = ""
	_preview_dragging = false
	camera.placement_mode = false
	chain = false
	plan = {}
	battle.show_plan(plan)
	overlay.marquee = Rect2()


func _update_plan() -> void:
	plan = world.preview(_controlled_faction(), placement_kind, _preview_start, _preview_end)
	var site := _preview_start if Catalog.WALLS.has(placement_kind) else _preview_end
	if plan.valid and not world.find_builder(_controlled_faction(), Vector2(site)):
		plan.valid = false
		plan.reason = "No available Peasant"
		for tile in plan.tiles:
			tile.valid = false
	battle.show_plan(plan)


func confirm_placement() -> void:
	if not plan.get("valid", false):
		return
	if not _commit_placement():
		_update_plan()
		_refresh_controls()
		return
	battle.pulse(Vector2(_preview_end), false)
	if chain:
		plan = {}
		battle.show_plan(plan)
		_refresh_controls()
	else:
		open_menu("")


func _commit_placement() -> bool:
	if not world.build_with_worker(_controlled_faction(), placement_kind, _preview_start, _preview_end):
		return false
	Audio.play("build")
	Audio.play_voice("peasant", "build")
	return true


func _refresh_controls() -> void:
	if hud:
		hud.refresh()
