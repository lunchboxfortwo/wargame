extends "battlefield.gd"

signal ended(result: int)

const Setup := preload("res://sim/skirmish_setup.gd")

var settings := {}
var boarding_ship := 0
var _ended := false

var attack_mode := false

func _ready() -> void:
	world = World.new(map.walkable, map.tower_ramp)
	if settings.is_empty():
		_seed_match()
	else:
		Setup.seed(world, map.map_id, [settings.player, settings.opponent], settings.difficulty)
		selected = [_actor_of_kind("peasant", 0, true).id]
	_open_battlefield()

	hud = Hud.new()
	hud.layer = 2
	hud.game = self
	add_child(hud)

	frame_match()
	battle.sync(0.0)


func _process(delta: float) -> void:
	if _ended:
		return
	world.advance(minf(delta, 0.25))
	for id in selected.duplicate():
		if not world.actors.has(id) or world.actors[id].carrier != 0:
			selected.erase(id)
	if not placement_kind.is_empty() and not plan.is_empty():
		_update_plan()
	battle.sync(delta)
	if not world.beacons.is_empty():
		map.refresh_beacons(world.beacons)
	hud.refresh()
	if world.match_result != -1:
		_ended = true
		_clear_context()
		hud.refresh()
		camera.set_process_unhandled_input(false)
		camera.set_process_input(false)
		Audio.play_music("menu")
		if world.match_result != -2:
			Audio.play("victory" if world.match_result == 0 else "defeat")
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
		world.spawn(entry[0], entry[1], _showcase_point(Vector2(entry[2], entry[3])))

	for x in range(18, 28):
		var kind := "stone_wall_segment"
		if x == 18:
			kind = "stone_wall_tower"
		elif x == 23:
			kind = "stone_wall_gate"
		elif x == 27:
			kind = "stone_wall_stairs"
		world.spawn(kind, 1, _showcase_point(Vector2(x, 3)), Vector2.UP)

	var wood := world.add_source("oak_tree", _showcase_point(Vector2(-44, 0)), "Wood", 160)
	var metal := world.add_source("metal_ore", _showcase_point(Vector2(-44, -5)), "Metal", 180)
	var gold := world.add_source("gold_ore", _showcase_point(Vector2(-31, 6)), "Gold", 160)
	var farm := _actor_of_kind("wheat_farm", 0)
	for source in [wood, metal, gold, farm]:
		var at: Vector2 = source.position + Vector2(0.0, -1.7) if source != farm else _showcase_point(Vector2(-34, 1))
		var worker := world.spawn("peasant", 0, at)
		world.order_units(0, [worker.id], "gather", source.position, source.id)
	world.add_source("pine_tree", _showcase_point(Vector2(-20, -7)), "Wood", 175)
	world.add_source("oak_tree", _showcase_point(Vector2(41, 4)), "Wood", 175)
	world.add_source("gold_ore", _showcase_point(Vector2(38, -3)), "Gold", 175)
	world.add_source("metal_ore", _showcase_point(Vector2(27, 9)), "Metal", 175)

	for entry in [
		["peasant", 0, -32, 2], ["peasant", 0, -30, 2],
		["spearman", 0, -27, 1], ["spearman", 0, -25, 1], ["swordsman", 0, -23, 0],
		["archer", 0, -27, 3], ["archer", 0, -25, 3], ["catapult", 0, -22, 3],
		["fishing_boat", 0, -10, 16], ["spearman", 1, 22, 6], ["spearman", 1, 24, 6],
		["archer", 1, 21, 8], ["archer", 1, 25, 8], ["heavy_knight", 1, 26, 6],
		["battering_ram", 1, 22, 10], ["war_galley", 1, 7, -15],
	]:
		var faction: int = entry[1]
		world.spawn(entry[0], faction, _showcase_point(Vector2(entry[2], entry[3])), Vector2.RIGHT if faction == 0 else Vector2.LEFT)

	Setup.add_resource_clusters(world, Setup.keep_position(map.map_id, 0), 1)
	Setup.add_resource_clusters(world, Setup.keep_position(map.map_id, 1), -1)
	var fishing := _actor_of_kind("fishing_boat", 0)
	world.order_units(0, [fishing.id], "move", Vector2(-7, 28))
	selected = [_actor_of_kind("peasant", 0, true).id]


# Preserve the staged opening formation while moving it with the wider islands.
func _showcase_point(point: Vector2) -> Vector2:
	if absf(point.x) < 17.0:
		return (point * Vector2(1.7, 1.65)).round()
	var faction := 0 if point.x < 0 else 1
	var old_keep := Vector2(-34, -5) if faction == 0 else Vector2(33, 6)
	return Setup.keep_position(map.map_id, faction) + point - old_keep


func _actor_of_kind(kind: String, faction: int, idle := false) -> Actor:
	for actor in world.actors.values():
		if actor.kind == kind and actor.faction == faction and (not idle or actor.order == "idle"):
			return actor
	return null


func has_worker() -> bool:
	for id in selected:
		var actor: Actor = world.actors.get(id)
		if actor and actor.kind == "peasant":
			return true
	return false


func _select(ids: Array) -> void:
	_clear_context()
	super._select(ids)
	if hud:
		hud.refresh()


func open_menu(screen: String) -> void:
	boarding_ship = 0
	attack_mode = false
	super.open_menu(screen)


func _clear_context() -> void:
	boarding_ship = 0
	attack_mode = false
	menu = ""
	_clear_placement()


func squad_order(order: String) -> void:
	boarding_ship = 0
	if order == "Attack-Move":
		attack_mode = not attack_mode
	else:
		attack_mode = false
		_issue_order(order.to_lower())
	hud.refresh()


func upgrade() -> void:
	world.upgrade(0)
	hud.refresh()


func toggle_deploy() -> void:
	var speaker: Actor
	var intent := ""
	for id in selected:
		var actor: Actor = world.actors.get(id)
		if _can_speak(actor) and actor.definition.has("deploy_ticks") and actor.deploy_state in ["packed", "deployed"]:
			speaker = actor
			intent = "deploy" if actor.deploy_state == "packed" else "pack"
			break
	world.toggle_deploy(0, selected)
	if speaker:
		Audio.play_voice(speaker.kind, intent)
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


func _issue_order(order: String, point := Vector2.ZERO, target_id := 0) -> void:
	world.order_units(0, selected, order, point, target_id)
	Audio.play("order")
	if order == "stop":
		return
	for id in selected:
		var actor: Actor = world.actors.get(id)
		if _can_speak(actor) and (actor.order == order or (order == "gather" and actor.order == "deliver")):
			Audio.play_voice(actor.kind, order)
			break


func _board_units(ship_id: int, passengers: Array, speaker: Actor) -> void:
	world.board(0, ship_id, passengers)
	for id in passengers:
		var actor: Actor = world.actors.get(id)
		if _can_speak(actor) and actor.order == "board" and actor.target == ship_id:
			Audio.play_voice(speaker.kind if _can_speak(speaker) else actor.kind, "board")
			break


func _tap(screen: Vector2) -> void:
	if not placement_kind.is_empty():
		return
	var actor := _pick_actor(screen)
	var point: Vector2 = map.pick_ground(screen)
	var primary := primary_actor()
	if not actor and primary and primary.is_unit() and boarding_ship == 0:
		actor = _near_order_target(point, not attack_mode and has_worker())
	if boarding_ship != 0:
		if actor and actor.faction == 0 and actor.is_unit() and not actor.is_naval():
			_board_units(boarding_ship, [actor.id], world.actors.get(boarding_ship))
		else:
			boarding_ship = 0
	elif attack_mode and primary and primary.is_unit():
		var enemy := actor and actor.faction >= 0 and not world.allied(0, actor.faction)
		_issue_order("attack" if enemy else "attack_move", point, actor.id if enemy else 0)
		battle.pulse(actor.position if enemy else point, true)
		attack_mode = false
	elif actor and actor.faction == 0:
		if primary and primary.is_unit() and not primary.is_naval() and actor.definition.has("capacity"):
			_board_units(actor.id, selected, null)
			_select([actor.id])
		elif primary and has_worker() and actor.kind == "wheat_farm":
			_issue_order("gather", actor.position, actor.id)
			battle.pulse(actor.position, false)
		elif primary and has_worker() and (not actor.is_unit() or actor.is_naval()) and actor.hp < actor.max_hp:
			_issue_order("repair", actor.position, actor.id)
		elif primary and primary.is_unit() and actor.is_wall():
			_issue_order("move", actor.position)
			battle.pulse(actor.position, false)
		else:
			_select_tap(actor, screen)
	elif primary and primary.is_unit():
		if actor and actor.faction >= 0:
			_issue_order("attack", actor.position, actor.id)
			battle.pulse(actor.position, true)
		elif actor and not actor.resource.is_empty() and has_worker():
			_issue_order("gather", actor.position, actor.id)
			battle.pulse(actor.position, false)
		else:
			_issue_order("move", point)
			battle.pulse(point, false)
	elif not actor:
		_select([])
	hud.refresh()
