extends Node3D

signal ended(result: int)

const Setup := preload("res://sim/skirmish_setup.gd")
const World := preload("res://sim/world.gd")
const Actor := preload("res://sim/actor.gd")
const Catalog := preload("res://data/roster.gd")
const View := preload("res://rendering/battle_view.gd")
const Overlay := preload("res://rendering/battle_overlay.gd")
const Hud := preload("res://ui/map_hud.gd")

var settings := {}
var boarding_ship := 0
var _ended := false
var map
var camera
var world: World
var battle: View
var overlay: Overlay
var selected: Array = []
var views: Dictionary:
	get: return battle.actors

var attack_mode := false
var placement_kind := ""
var menu := ""
var plan := {}
var hud: Hud
var _placement_parent := "build"
var _drag_start := Vector2.ZERO
var _last_tap := -1000
var _last_tap_kind := ""
var _last_tap_point := Vector2.ZERO
var _idle_index := 0
var _preview_start := Vector2i.ZERO
var _preview_end := Vector2i.ZERO
var _preview_dragging := false


func _ready() -> void:
	world = World.new(map.walkable, map.tower_ramp)
	if settings.is_empty():
		_seed_match()
	else:
		Setup.seed(world, map.map_id, [settings.player, settings.opponent], settings.difficulty)
		selected = [_actor_of_kind("peasant", 0, true).id]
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

	hud = Hud.new()
	hud.layer = 2
	hud.game = self
	add_child(hud)

	camera.frame(Vector2(-31, -2), 31.0, true)
	camera.tapped.connect(_tap)
	camera.drag_started.connect(_start_drag)
	camera.drag_updated.connect(_update_drag)
	camera.drag_finished.connect(_finish_drag)
	battle.sync(0.0)


func _process(delta: float) -> void:
	if _ended:
		return
	world.advance(minf(delta, 0.25))
	for id in selected.duplicate():
		if not world.actors.has(id) or world.actors[id].carrier != 0:
			selected.erase(id)
	if menu != "" and not has_worker():
		_clear_context()
	if _preview_dragging:
		_update_plan()
	battle.sync(delta)
	hud.refresh()
	if world.match_result != -1:
		_ended = true
		_clear_context()
		camera.set_process_unhandled_input(false)
		camera.set_process_input(false)
		ended.emit(world.match_result)


func _seed_match() -> void:
	var stock := {"Food": 180, "Wood": 325, "Metal": 110, "Gold": 125}
	world.add_faction(0, stock)
	world.add_faction(1, stock)
	for entry in [
		["keep", 0, -34, -5], ["house", 0, -40, -2], ["house", 0, -38, -9],
		["barracks", 0, -27, -6], ["storage", 0, -41, 2], ["wheat_farm", 0, -36, 1],
		["shooting_range", 0, -31, -11],
		["keep", 1, 33, 6], ["house", 1, 38, 3], ["barracks", 1, 37, 11],
		["wheat_farm", 1, 30, 11], ["siege_workshop", 1, 30, 15],
	]:
		world.spawn(entry[0], entry[1], Vector2(entry[2], entry[3]))

	for x in range(18, 28):
		var kind := "stone_wall_segment"
		if x == 18:
			kind = "stone_wall_tower"
		elif x == 23:
			kind = "stone_wall_gate"
		elif x == 27:
			kind = "stone_wall_stairs"
		world.spawn(kind, 1, Vector2(x, 3), Vector2.UP)

	var wood := world.add_source("oak_tree", Vector2(-44, 0), "Wood", 160)
	var metal := world.add_source("metal_ore", Vector2(-44, -5), "Metal", 180)
	var gold := world.add_source("gold_ore", Vector2(-31, 6), "Gold", 160)
	var farm := _actor_of_kind("wheat_farm", 0)
	for source in [wood, metal, gold, farm]:
		var at: Vector2 = source.position + Vector2(0.0, -1.7) if source != farm else Vector2(-34, 1)
		var worker := world.spawn("peasant", 0, at)
		world.order_units(0, [worker.id], "gather", source.position, source.id)
	world.add_source("pine_tree", Vector2(-20, -7), "Wood", 175)
	world.add_source("oak_tree", Vector2(41, 4), "Wood", 175)
	world.add_source("gold_ore", Vector2(38, -3), "Gold", 175)
	world.add_source("metal_ore", Vector2(27, 9), "Metal", 175)

	for entry in [
		["peasant", 0, -32, 2], ["peasant", 0, -30, 2],
		["spearman", 0, -27, 1], ["spearman", 0, -25, 1], ["swordsman", 0, -23, 0],
		["archer", 0, -27, 3], ["archer", 0, -25, 3], ["catapult", 0, -22, 3],
		["fishing_boat", 0, -16, 14], ["spearman", 1, 22, 6], ["spearman", 1, 24, 6],
		["archer", 1, 21, 8], ["archer", 1, 25, 8], ["heavy_knight", 1, 26, 6],
		["battering_ram", 1, 22, 10], ["war_galley", 1, 7, -15],
	]:
		var faction: int = entry[1]
		world.spawn(entry[0], faction, Vector2(entry[2], entry[3]), Vector2.RIGHT if faction == 0 else Vector2.LEFT)

	Setup.add_resource_clusters(world, Vector2(-34, -5), 1)
	Setup.add_resource_clusters(world, Vector2(33, 6), -1)
	var fishing := _actor_of_kind("fishing_boat", 0)
	world.order_units(0, [fishing.id], "move", Vector2(-4, 17))
	selected = [_actor_of_kind("peasant", 0, true).id]


func _actor_of_kind(kind: String, faction: int, idle := false) -> Actor:
	for actor in world.actors.values():
		if actor.kind == kind and actor.faction == faction and (not idle or actor.order == "idle"):
			return actor
	return null


func primary_actor() -> Actor:
	return world.actors.get(selected[0]) if not selected.is_empty() else null


func selection_is_same_kind() -> bool:
	var actor := primary_actor()
	for id in selected:
		if world.actors[id].kind != actor.kind:
			return false
	return true


func has_worker() -> bool:
	for id in selected:
		if world.actors[id].kind == "peasant":
			return true
	return false


func toggle_pan() -> void:
	camera.pan_mode = not camera.pan_mode
	hud.refresh()


func select_idle() -> void:
	var ids := world.idle_workers(0)
	if ids.is_empty():
		return
	var id: int = ids[_idle_index % ids.size()]
	_idle_index += 1
	_select([id])
	if not get_viewport().get_visible_rect().has_point(screen_center(id)):
		camera.frame(world.actors[id].position, 25.0)


func select_army() -> void:
	var ids := []
	for id in world.actors:
		var actor: Actor = world.actors[id]
		if actor.faction == 0 and actor.is_unit() and actor.definition.has("attack") and actor.kind != "peasant" and actor.carrier == 0:
			ids.append(id)
	_select(ids)


func _select(ids: Array) -> void:
	_clear_context()
	selected = ids
	hud.refresh()


func open_menu(screen: String) -> void:
	_clear_context()
	if has_worker():
		menu = screen
	hud.refresh()


func arm_placement(kind: String) -> void:
	_placement_parent = menu
	menu = "placement"
	placement_kind = kind
	camera.placement_mode = true
	hud.refresh()


func back() -> void:
	var previous := _placement_parent if menu == "placement" else ""
	open_menu(previous)


func _clear_context() -> void:
	boarding_ship = 0
	attack_mode = false
	menu = ""
	placement_kind = ""
	_preview_dragging = false
	camera.placement_mode = false
	plan = {}
	battle.show_plan(plan)
	overlay.marquee = Rect2()


func squad_order(order: String) -> void:
	boarding_ship = 0
	if order == "Attack-Move":
		attack_mode = not attack_mode
	else:
		attack_mode = false
		world.order_units(0, selected, order.to_lower())
	hud.refresh()


func upgrade() -> void:
	world.upgrade(0)
	hud.refresh()


func toggle_deploy() -> void:
	world.toggle_deploy(0, selected)
	hud.refresh()


func arm_boarding() -> void:
	var actor := primary_actor()
	if actor and actor.definition.has("capacity"):
		boarding_ship = 0 if boarding_ship == actor.id else actor.id
		attack_mode = false
		hud.refresh()


func unload() -> void:
	var actor := primary_actor()
	if actor:
		world.unload(0, actor.id)
		hud.refresh()


func train(kind: String) -> void:
	var actor := primary_actor()
	if actor:
		world.train(actor.id, 0, kind)
		hud.refresh()


func exchange(resource: String, buy: bool) -> void:
	var actor := primary_actor()
	if actor:
		world.exchange(actor.id, 0, resource, buy)
		hud.refresh()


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


func _near_order_target(point: Vector2, gather: bool) -> Actor:
	var best: Actor
	var distance := 1.5
	var viewport := get_viewport().get_visible_rect()
	for id in views:
		var candidate: Actor = world.actors.get(id)
		if not candidate or candidate.hp <= 0 or candidate.carrier != 0:
			continue
		var enemy := candidate.faction >= 0 and not world.allied(0, candidate.faction)
		var source := gather and not candidate.resource.is_empty() and not enemy
		if not enemy and not source:
			continue
		var separation := point.distance_to(candidate.position) - candidate.radius()
		if separation <= distance and viewport.has_point(screen_center(candidate.id)):
			best = candidate
			distance = separation
	return best


func _tap(screen: Vector2) -> void:
	var actor := _pick_actor(screen)
	var point: Vector2 = map.pick_ground(screen)
	var primary := primary_actor()
	if not actor and primary and primary.is_unit() and boarding_ship == 0:
		actor = _near_order_target(point, not attack_mode and has_worker())
	if boarding_ship != 0:
		if actor and actor.faction == 0 and actor.is_unit() and not actor.is_naval():
			world.board(0, boarding_ship, [actor.id])
		else:
			boarding_ship = 0
	elif attack_mode and primary and primary.is_unit():
		var enemy := actor and actor.faction >= 0 and not world.allied(0, actor.faction)
		world.order_units(0, selected, "attack" if enemy else "attack_move", point, actor.id if enemy else 0)
		battle.pulse(actor.position if enemy else point, true)
		attack_mode = false
	elif actor and actor.faction == 0:
		if primary and primary.is_unit() and not primary.is_naval() and actor.definition.has("capacity"):
			world.board(0, actor.id, selected)
			_select([actor.id])
		elif primary and has_worker() and actor.kind == "wheat_farm":
			world.order_units(0, selected, "gather", actor.position, actor.id)
			battle.pulse(actor.position, false)
		elif primary and has_worker() and (not actor.is_unit() or actor.is_naval()) and actor.hp < actor.max_hp:
			world.order_units(0, selected, "repair", actor.position, actor.id)
		elif primary and primary.is_unit() and actor.is_wall():
			world.order_units(0, selected, "move", actor.position)
			battle.pulse(actor.position, false)
		else:
			_select_tap(actor, screen)
	elif primary and primary.is_unit():
		if actor and actor.faction >= 0:
			world.order_units(0, selected, "attack", actor.position, actor.id)
			battle.pulse(actor.position, true)
		elif actor and not actor.resource.is_empty() and has_worker():
			world.order_units(0, selected, "gather", actor.position, actor.id)
			battle.pulse(actor.position, false)
		else:
			world.order_units(0, selected, "move", point)
			battle.pulse(point, false)
	elif not actor:
		_select([])
	hud.refresh()


func _select_tap(actor: Actor, screen: Vector2) -> void:
	var now := Time.get_ticks_msec()
	var ids := [actor.id]
	if actor.is_unit() and _last_tap_kind == actor.kind and now - _last_tap < 390 and screen.distance_to(_last_tap_point) < 64.0:
		var viewport := get_viewport().get_visible_rect()
		ids.clear()
		for id in views:
			var candidate: Actor = world.actors[id]
			if candidate.faction == 0 and candidate.kind == actor.kind and viewport.has_point(screen_center(id)):
				ids.append(id)
	_last_tap = now
	_last_tap_kind = actor.kind
	_last_tap_point = screen
	_select(ids)


func _start_drag(screen: Vector2) -> void:
	_drag_start = screen
	if menu == "placement":
		_preview_start = Vector2i(map.pick_ground(screen).round())
		_preview_dragging = true
		_update_drag(screen)


func _update_drag(screen: Vector2) -> void:
	if _preview_dragging:
		_preview_end = Vector2i(map.pick_ground(screen).round())
		_update_plan()
	else:
		overlay.marquee = Rect2(_drag_start, screen - _drag_start).abs()


func _update_plan() -> void:
	plan = world.preview(0, placement_kind, _preview_start, _preview_end)
	battle.show_plan(plan)
	hud.refresh()


func _finish_drag(screen: Vector2, canceled: bool) -> void:
	if _preview_dragging:
		if not canceled:
			_update_drag(screen)
		_preview_dragging = false
		if not canceled and plan.valid:
			world.build(0, placement_kind, _preview_start, _preview_end)
			battle.pulse(Vector2(_preview_end), false)
			_clear_context()
		elif canceled:
			plan.clear()
			battle.show_plan(plan)
		hud.refresh()
		return

	overlay.marquee = Rect2()
	if canceled:
		return
	var ids := []
	var rectangle := Rect2(_drag_start, screen - _drag_start).abs()
	for id in views:
		var actor: Actor = world.actors.get(id)
		if actor and actor.faction == 0 and actor.is_unit() and rectangle.has_point(screen_center(id)):
			ids.append(id)
	_select(ids)
